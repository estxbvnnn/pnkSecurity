#!/bin/bash
# =============================================================================
# Carta Digital — script de despliegue versionado (pensado para que lo
# invoque Jenkins, pero tambien se puede correr a mano desde AWS CloudShell).
#
# Uso:
#   ./deploy.sh <ambiente> <version>
#
#   ambiente  -- hoy solo existe "produccion" (el Load Balancer + Auto
#                Scaling Group de scripts/aws/setup-load-balancer-asg.sh).
#                Cualquier otro valor es un error.
#   version   -- una rama, tag o commit de Git a desplegar (ej.
#                "carta-digital-nodejs" o un SHA como "0dac4d5").
#
# Que hace:
#   1. Crea una nueva version de la Launch Template existente, igual a la
#      actual salvo por el user-data (que ahora clona y hace checkout de
#      <version> en vez de seguir siempre la punta de la rama, y fija
#      APP_VERSION=<version> para que /health informe que version corre).
#   2. Reemplaza las instancias del Auto Scaling Group una por una (nunca
#      todas juntas): mata una instancia vieja, espera a que la nueva quede
#      "healthy" en el Load Balancer, recien ahi sigue con la siguiente --
#      asi nunca queda el servicio sin ninguna instancia sana en el medio.
#      (No se usa "aws autoscaling start-instance-refresh" porque esta
#      bloqueado por las politicas de Service Control del Learner Lab de
#      AWS Academy -- ver docs/infraestructura-load-balancer-auto-scaling.md).
#   3. Verifica, pegandole directo a cada instancia nueva por su IP privada
#      (no solo al Load Balancer, que podria estar devolviendo una instancia
#      vieja todavia sana), que /health responda version=<version>.
#
# Codigo de salida: 0 si el despliegue y la verificacion de TODAS las
# instancias terminaron bien; distinto de 0 ante cualquier falla (version
# invalida, instancia que nunca queda sana, version desplegada que no
# coincide con la pedida) -- para que Jenkins pueda bloquear el pipeline.
# =============================================================================
set -uo pipefail

AMBIENTE="${1:?Uso: ./deploy.sh <ambiente> <version>}"
VERSION="${2:?Uso: ./deploy.sh <ambiente> <version>}"

REGION="${REGION:-us-east-1}"
NAME_PREFIX="${NAME_PREFIX:-carta-digital}"
GITHUB_REPO="${GITHUB_REPO:-https://github.com/estxbvnnn/pnkSecurity.git}"
ASG_NAME="${ASG_NAME:-${NAME_PREFIX}-asg}"
LT_NAME="${LT_NAME:-${NAME_PREFIX}-lt}"
TG_NAME="${TG_NAME:-${NAME_PREFIX}-tg}"

if [ "$AMBIENTE" != "produccion" ]; then
  echo "ERROR: ambiente desconocido '$AMBIENTE'. Solo existe 'produccion' hoy." >&2
  exit 1
fi

# Variables sensibles -- nunca hardcodeadas, nunca impresas, nunca commiteadas.
: "${DB_HOST:?Falta DB_HOST (endpoint de RDS)}"
: "${DB_PASSWORD:?Falta DB_PASSWORD (contraseña de carta_app)}"
: "${SESSION_SECRET:?Falta SESSION_SECRET}"

echo "== [$AMBIENTE] Desplegando versión '$VERSION' =="

# --------------------------------------------------- 1) Validar la version
echo "-- Verificando que '$VERSION' exista en el repositorio --"
if ! git ls-remote --exit-code "$GITHUB_REPO" "$VERSION" >/dev/null 2>&1 \
   && ! git ls-remote --exit-code "$GITHUB_REPO" "refs/tags/$VERSION" >/dev/null 2>&1; then
  # No es una rama ni un tag conocido -- puede ser un SHA de commit exacto,
  # que ls-remote no resuelve por nombre. Se deja seguir (el checkout real
  # dentro del user-data es la validacion definitiva) pero se avisa.
  echo "  (no es una rama/tag con nombre conocido -- se asume que es un commit SHA)"
fi

# --------------------------------------------------- 2) Nueva version de la Launch Template
echo "-- Leyendo la Launch Template actual (\$Latest) --"
LT_DATA_JSON=$(aws ec2 describe-launch-template-versions --region "$REGION" \
  --launch-template-name "$LT_NAME" --versions '$Latest' \
  --query 'LaunchTemplateVersions[0].LaunchTemplateData.{ImageId:ImageId,InstanceType:InstanceType,KeyName:KeyName,SecurityGroupIds:SecurityGroupIds}' \
  --output json)
if [ -z "$LT_DATA_JSON" ] || [ "$LT_DATA_JSON" = "null" ]; then
  echo "ERROR: no se pudo leer la Launch Template '$LT_NAME'. ¿Corriste setup-load-balancer-asg.sh alguna vez?" >&2
  exit 1
fi

USER_DATA_FILE=$(mktemp)
cat > "$USER_DATA_FILE" <<USERDATA
#!/bin/bash
set -e
dnf install -y docker git
systemctl enable --now docker
mkdir -p /usr/local/lib/docker/cli-plugins
curl -sL "https://github.com/docker/compose/releases/download/v2.29.7/docker-compose-linux-\$(uname -m)" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
rm -rf /opt/carta-digital
git clone "$GITHUB_REPO" /opt/carta-digital
cd /opt/carta-digital
git checkout "$VERSION"
cat > .env.prod <<ENVEOF
NODE_ENV=production
PORT=80
PGHOST=$DB_HOST
PGPORT=5432
PGDATABASE=carta_digital
PGUSER=carta_app
PGPASSWORD=$DB_PASSWORD
PGSSL=true
SESSION_SECRET=$SESSION_SECRET
APP_VERSION=$VERSION
ENVEOF
touch .env.dev .env.qa
docker compose up -d --build app-prod
USERDATA

LT_PAYLOAD=$(python3 -c "
import json, base64, sys
data = json.load(sys.stdin)
data['UserData'] = base64.b64encode(open('$USER_DATA_FILE', 'rb').read()).decode()
print(json.dumps(data))
" <<< "$LT_DATA_JSON")
rm -f "$USER_DATA_FILE"

echo "-- Creando nueva version de la Launch Template (version=$VERSION) --"
aws ec2 create-launch-template-version --region "$REGION" \
  --launch-template-name "$LT_NAME" --source-version '$Latest' \
  --launch-template-data "$LT_PAYLOAD" >/dev/null
NUEVA_VERSION=$(aws ec2 describe-launch-template-versions --region "$REGION" \
  --launch-template-name "$LT_NAME" --versions '$Latest' \
  --query 'LaunchTemplateVersions[0].VersionNumber' --output text)
aws ec2 modify-launch-template --region "$REGION" --launch-template-name "$LT_NAME" \
  --default-version "$NUEVA_VERSION" >/dev/null
echo "Launch Template actualizada a la version $NUEVA_VERSION."

# --------------------------------------------------- 3) Reemplazo gradual (rolling)
TG_ARN=$(aws elbv2 describe-target-groups --region "$REGION" --names "$TG_NAME" \
  --query 'TargetGroups[0].TargetGroupArn' --output text)

esperar_salud() {
  # $1 = instance-id a esperar que este "healthy" en el target group.
  # 40 intentos * 15s = 10 minutos -- instalar Docker + clonar + compilar
  # a veces tarda mas de los 5 minutos originales.
  local instancia="$1"
  local intentos=0
  while [ "$intentos" -lt 40 ]; do
    local estado
    estado=$(aws elbv2 describe-target-health --region "$REGION" --target-group-arn "$TG_ARN" \
      --targets "Id=$instancia" --query 'TargetHealthDescriptions[0].TargetHealth.State' --output text 2>/dev/null)
    if [ "$estado" = "healthy" ]; then
      return 0
    fi
    sleep 15
    intentos=$((intentos + 1))
  done
  return 1
}

echo "-- Instancias actuales del Auto Scaling Group --"
INSTANCIAS_VIEJAS=$(aws autoscaling describe-auto-scaling-groups --region "$REGION" \
  --auto-scaling-group-names "$ASG_NAME" \
  --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`].InstanceId' --output text)

if [ -z "$INSTANCIAS_VIEJAS" ]; then
  echo "ERROR: el Auto Scaling Group '$ASG_NAME' no tiene instancias InService para reemplazar." >&2
  exit 1
fi

for instancia in $INSTANCIAS_VIEJAS; do
  echo "-- Reemplazando instancia $instancia --"
  ANTES=$(aws autoscaling describe-auto-scaling-groups --region "$REGION" \
    --auto-scaling-group-names "$ASG_NAME" \
    --query 'AutoScalingGroups[0].Instances[].InstanceId' --output text)

  aws autoscaling terminate-instance-in-auto-scaling-group --region "$REGION" \
    --instance-id "$instancia" --no-should-decrement-desired-capacity >/dev/null

  echo "   Esperando a que aparezca la instancia de reemplazo..."
  NUEVA_INSTANCIA=""
  intentos=0
  while [ -z "$NUEVA_INSTANCIA" ] && [ "$intentos" -lt 20 ]; do
    sleep 15
    AHORA=$(aws autoscaling describe-auto-scaling-groups --region "$REGION" \
      --auto-scaling-group-names "$ASG_NAME" \
      --query 'AutoScalingGroups[0].Instances[].InstanceId' --output text)
    for id in $AHORA; do
      if [[ "$ANTES" != *"$id"* ]]; then
        NUEVA_INSTANCIA="$id"
      fi
    done
    intentos=$((intentos + 1))
  done

  if [ -z "$NUEVA_INSTANCIA" ]; then
    echo "ERROR: no aparecio una instancia de reemplazo para $instancia." >&2
    exit 1
  fi

  echo "   Instancia nueva: $NUEVA_INSTANCIA -- esperando que quede healthy..."
  if ! esperar_salud "$NUEVA_INSTANCIA"; then
    echo "ERROR: $NUEVA_INSTANCIA nunca quedo healthy en el target group. Despliegue fallido." >&2
    exit 1
  fi
  echo "   OK: $NUEVA_INSTANCIA healthy."

  # Verificacion de version real. Quien corre este script (Jenkins) vive en
  # una VPC distinta a la de las instancias, asi que no tiene ruta de red a
  # su IP privada -- se verifica por SSH a la IP publica (el security group
  # de la app deja 22 abierto) y se corre el curl DESDE la propia instancia.
  IP_PUBLICA=$(aws ec2 describe-instances --region "$REGION" --instance-ids "$NUEVA_INSTANCIA" \
    --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
  VERSION_DESPLEGADA=$(ssh -o StrictHostKeyChecking=no -o ConnectTimeout=10 "ec2-user@$IP_PUBLICA" \
    "curl -s --max-time 10 http://127.0.0.1/health" 2>/dev/null \
    | python3 -c "import json,sys; print(json.load(sys.stdin).get('version',''))" 2>/dev/null)
  if [ "$VERSION_DESPLEGADA" != "$VERSION" ]; then
    echo "ERROR: /health de $NUEVA_INSTANCIA informo version '$VERSION_DESPLEGADA', se esperaba '$VERSION'." >&2
    exit 1
  fi
  echo "   Version confirmada en $NUEVA_INSTANCIA: $VERSION_DESPLEGADA"
done

echo ""
echo "============================================================================="
echo " Despliegue de '$VERSION' a [$AMBIENTE] completado y verificado en todas las instancias."
echo "============================================================================="
exit 0
