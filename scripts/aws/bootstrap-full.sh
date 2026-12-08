#!/bin/bash
# =============================================================================
# Carta Digital — reconstrucción COMPLETA desde cero en una cuenta/lab de AWS
# nueva (RDS Multi-AZ + Load Balancer + Auto Scaling + Jenkins, todo junto).
#
# Para cuando se perdió el acceso a la cuenta anterior (sesión de AWS Academy
# vencida/reseteada) y hay que levantar todo de nuevo en una cuenta vacía,
# sin tener que repetir a mano los pasos de migrate-to-rds.sh +
# setup-load-balancer-asg.sh + instalar Jenkins manualmente.
#
# Corré esto en AWS CLOUDSHELL de la cuenta NUEVA, parado en la raíz del
# repo ya clonado:
#
#   git clone --branch carta-digital-nodejs --single-branch \
#     https://github.com/estxbvnnn/pnkSecurity.git
#   cd pnkSecurity
#   chmod +x scripts/aws/bootstrap-full.sh
#   ./scripts/aws/bootstrap-full.sh
#
# No hace falta exportar nada a mano: si no definís las contraseñas/secretos,
# el script genera valores aleatorios seguros y los imprime al final (y los
# deja guardados en $HOME/carta-digital-deploy-info.txt). Si querés fijar
# alguno vos mismo, exportalo ANTES de correr (ver lista de variables más
# abajo, sección "Config").
#
# QUÉ HACE (de punta a punta, sin pasos manuales intermedios):
#   1. Security groups (ALB, instancias de la app, Jenkins, RDS).
#   2. Key pair nueva (se guarda el .pem en $HOME — con ESE se entra por SSH
#      de ahora en adelante; el de la cuenta anterior ya no sirve).
#   3. RDS PostgreSQL Multi-AZ, sin acceso público, security group propio.
#   4. Carga el esquema + los datos reales (db/init.sql) contra RDS --
#      abriendo el security group de RDS a la IP de ESTA sesión de
#      CloudShell SOLO mientras dura la carga, y cerrándolo de nuevo apenas
#      termina.
#   5. Instancia de Jenkins (Ubuntu): instala Jenkins, Java, Node.js, AWS
#      CLI, git, OWASP Dependency-Check, un Postgres local (para la base de
#      pruebas del pipeline) y arranca Jenkins YA CONFIGURADO (usuario admin,
#      las 6 credenciales que pide el Jenkinsfile, y el job
#      "carta-digital-pipeline" apuntando a este repo) -- sin pasar por el
#      asistente de instalación.
#   6. Target Group + Application Load Balancer + Launch Template + Auto
#      Scaling Group (min 1 / deseadas 2 / max 4, en 2+ zonas).
#
# QUÉ NO HACE (pasos manuales que siguen siendo tuyos):
#   - Actualizar el ORIGIN del Worker de Cloudflare al DNS nuevo del ALB.
#   - Refrescar las 3 credenciales de AWS en Jenkins cuando venzan (son
#     temporales del Learner Lab -- ver README.md de esta carpeta).
#   - Lanzar el primer build en Jenkins ("Build Now").
#
# Es RE-EJECUTABLE: si se corta a mitad de camino, podés correrlo de nuevo
# y salta lo que ya existe (mismo patrón que los scripts individuales).
# =============================================================================
set -uo pipefail

# --------------------------------------------------------------------- Config
REGION="${REGION:-us-east-1}"
NAME_PREFIX="${NAME_PREFIX:-carta-digital}"
KEY_NAME="${KEY_NAME:-carta-digital-key}"
GITHUB_REPO="${GITHUB_REPO:-https://github.com/estxbvnnn/pnkSecurity.git}"
GITHUB_BRANCH="${GITHUB_BRANCH:-carta-digital-nodejs}"
JENKINS_INSTANCE_TYPE="${JENKINS_INSTANCE_TYPE:-t3.medium}"
APP_INSTANCE_TYPE="${APP_INSTANCE_TYPE:-t3.micro}"
JENKINS_ADMIN_USER="${JENKINS_ADMIN_USER:-admin}"
NVD_API_KEY="${NVD_API_KEY:-}"   # opcional -- si no la tenés, esa etapa corre sin key (mas lenta, no bloquea igual)

RDS_MASTER_PASSWORD="${RDS_MASTER_PASSWORD:-}"
DB_PASSWORD="${DB_PASSWORD:-}"
SESSION_SECRET="${SESSION_SECRET:-}"
JENKINS_ADMIN_PASSWORD="${JENKINS_ADMIN_PASSWORD:-}"

gen_secret() { openssl rand -hex 20; }
[ -z "$RDS_MASTER_PASSWORD" ] && RDS_MASTER_PASSWORD="$(gen_secret)"
[ -z "$DB_PASSWORD" ] && DB_PASSWORD="$(gen_secret)"
[ -z "$SESSION_SECRET" ] && SESSION_SECRET="$(openssl rand -hex 32)"
[ -z "$JENKINS_ADMIN_PASSWORD" ] && JENKINS_ADMIN_PASSWORD="$(gen_secret)"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
INIT_SQL="$REPO_ROOT/db/init.sql"
INFO_FILE="$HOME/carta-digital-deploy-info.txt"

if [ ! -f "$INIT_SQL" ]; then
  echo "ERROR: no encuentro db/init.sql. Corré este script parado dentro del" >&2
  echo "repo clonado (./scripts/aws/bootstrap-full.sh), no copiado suelto." >&2
  exit 1
fi

echo "== Región: $REGION =="

# --------------------------------------------------------------- 1) Red / VPC
echo "== Detectando la VPC por defecto =="
VPC_ID=$(aws ec2 describe-vpcs --region "$REGION" --filters "Name=is-default,Values=true" \
  --query 'Vpcs[0].VpcId' --output text)
if [ "$VPC_ID" = "None" ] || [ -z "$VPC_ID" ]; then
  echo "ERROR: no hay VPC por defecto en esta cuenta/región. Hay que crear una" >&2
  echo "manualmente (aws ec2 create-default-vpc) o pasar VPC_ID a mano." >&2
  exit 1
fi
echo "VPC_ID=$VPC_ID"

SUBNET_IDS=$(aws ec2 describe-subnets --region "$REGION" \
  --filters "Name=vpc-id,Values=$VPC_ID" "Name=default-for-az,Values=true" \
  --query 'Subnets[].SubnetId' --output text)
SUBNET_ARRAY=($SUBNET_IDS)
if [ "${#SUBNET_ARRAY[@]}" -lt 2 ]; then
  echo "ERROR: menos de 2 subnets por defecto en $VPC_ID (hacen falta 2+ AZ)." >&2
  exit 1
fi
echo "Subnets: ${SUBNET_ARRAY[*]}"

# --------------------------------------------------------- 2) Security groups
sg_id_by_name() {
  aws ec2 describe-security-groups --region "$REGION" \
    --filters "Name=group-name,Values=$1" "Name=vpc-id,Values=$VPC_ID" \
    --query 'SecurityGroups[0].GroupId' --output text 2>/dev/null
}

echo "== Security group del ALB (80/443 desde internet) =="
ALB_SG_ID=$(sg_id_by_name "${NAME_PREFIX}-alb-sg")
if [ "$ALB_SG_ID" = "None" ] || [ -z "$ALB_SG_ID" ]; then
  ALB_SG_ID=$(aws ec2 create-security-group --region "$REGION" \
    --group-name "${NAME_PREFIX}-alb-sg" --description "ALB publico - Carta Digital" \
    --vpc-id "$VPC_ID" --query 'GroupId' --output text)
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$ALB_SG_ID" --protocol tcp --port 80 --cidr 0.0.0.0/0
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$ALB_SG_ID" --protocol tcp --port 443 --cidr 0.0.0.0/0
fi
echo "ALB_SG_ID=$ALB_SG_ID"

echo "== Security group de las instancias de la app (80 desde el ALB, 22 para SSH) =="
APP_SG_ID=$(sg_id_by_name "${NAME_PREFIX}-app-sg")
if [ "$APP_SG_ID" = "None" ] || [ -z "$APP_SG_ID" ]; then
  APP_SG_ID=$(aws ec2 create-security-group --region "$REGION" \
    --group-name "${NAME_PREFIX}-app-sg" --description "Instancias de app (ASG) - Carta Digital" \
    --vpc-id "$VPC_ID" --query 'GroupId' --output text)
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$APP_SG_ID" --protocol tcp --port 80 --source-group "$ALB_SG_ID"
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$APP_SG_ID" --protocol tcp --port 22 --cidr 0.0.0.0/0
fi
echo "APP_SG_ID=$APP_SG_ID"

echo "== Security group de Jenkins (8080 + 22 desde internet) =="
JENKINS_SG_ID=$(sg_id_by_name "${NAME_PREFIX}-jenkins-sg")
if [ "$JENKINS_SG_ID" = "None" ] || [ -z "$JENKINS_SG_ID" ]; then
  JENKINS_SG_ID=$(aws ec2 create-security-group --region "$REGION" \
    --group-name "${NAME_PREFIX}-jenkins-sg" --description "Jenkins - Carta Digital" \
    --vpc-id "$VPC_ID" --query 'GroupId' --output text)
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$JENKINS_SG_ID" --protocol tcp --port 8080 --cidr 0.0.0.0/0
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$JENKINS_SG_ID" --protocol tcp --port 22 --cidr 0.0.0.0/0
fi
echo "JENKINS_SG_ID=$JENKINS_SG_ID"

echo "== Security group de RDS (5432 solo desde app + Jenkins) =="
RDS_SG_ID=$(sg_id_by_name "${NAME_PREFIX}-rds-sg")
if [ "$RDS_SG_ID" = "None" ] || [ -z "$RDS_SG_ID" ]; then
  RDS_SG_ID=$(aws ec2 create-security-group --region "$REGION" \
    --group-name "${NAME_PREFIX}-rds-sg" --description "RDS Postgres - Carta Digital" \
    --vpc-id "$VPC_ID" --query 'GroupId' --output text)
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$RDS_SG_ID" --protocol tcp --port 5432 --source-group "$APP_SG_ID"
  aws ec2 authorize-security-group-ingress --region "$REGION" --group-id "$RDS_SG_ID" --protocol tcp --port 5432 --source-group "$JENKINS_SG_ID"
fi
echo "RDS_SG_ID=$RDS_SG_ID"

# --------------------------------------------------------------- 3) Key pair
echo "== Key pair ($KEY_NAME) =="
PEM_FILE="$HOME/${KEY_NAME}.pem"
if aws ec2 describe-key-pairs --region "$REGION" --key-names "$KEY_NAME" >/dev/null 2>&1; then
  echo "  (ya existe en AWS -- si no tenés el .pem guardado de antes, borrala y"
  echo "   volvé a correr este script: aws ec2 delete-key-pair --key-name $KEY_NAME)"
else
  aws ec2 create-key-pair --region "$REGION" --key-name "$KEY_NAME" \
    --query 'KeyMaterial' --output text > "$PEM_FILE"
  chmod 400 "$PEM_FILE"
  echo "  Guardada en $PEM_FILE -- bajala de CloudShell (Actions -> Download File)"
  echo "  y guardala, es la única forma de entrar por SSH de ahora en adelante."
fi

# --------------------------------------------------------------------- 4) RDS
DB_INSTANCE_ID="${NAME_PREFIX}-db"
DB_MASTER_USER="carta_admin"
echo "== RDS PostgreSQL Multi-AZ (tarda varios minutos) =="
if aws rds describe-db-instances --region "$REGION" --db-instance-identifier "$DB_INSTANCE_ID" >/dev/null 2>&1; then
  echo "  (la instancia RDS ya existe, no la recreo)"
else
  aws rds create-db-instance --region "$REGION" \
    --db-instance-identifier "$DB_INSTANCE_ID" \
    --engine postgres --engine-version 17.11 \
    --db-instance-class db.t3.micro \
    --allocated-storage 20 \
    --master-username "$DB_MASTER_USER" \
    --master-user-password "$RDS_MASTER_PASSWORD" \
    --vpc-security-group-ids "$RDS_SG_ID" \
    --db-subnet-group-name "${NAME_PREFIX}-subnet-group" 2>/dev/null || {
      aws rds create-db-subnet-group --region "$REGION" \
        --db-subnet-group-name "${NAME_PREFIX}-subnet-group" \
        --db-subnet-group-description "Carta Digital RDS subnets" \
        --subnet-ids "${SUBNET_ARRAY[@]}" >/dev/null
      aws rds create-db-instance --region "$REGION" \
        --db-instance-identifier "$DB_INSTANCE_ID" \
        --engine postgres --engine-version 17.11 \
        --db-instance-class db.t3.micro \
        --allocated-storage 20 \
        --master-username "$DB_MASTER_USER" \
        --master-user-password "$RDS_MASTER_PASSWORD" \
        --vpc-security-group-ids "$RDS_SG_ID" \
        --db-subnet-group-name "${NAME_PREFIX}-subnet-group" \
        --no-publicly-accessible --multi-az \
        --backup-retention-period 7 --storage-type gp3 >/dev/null
    }
fi
echo "Esperando a que RDS quede disponible..."
aws rds wait db-instance-available --region "$REGION" --db-instance-identifier "$DB_INSTANCE_ID"
DB_HOST=$(aws rds describe-db-instances --region "$REGION" --db-instance-identifier "$DB_INSTANCE_ID" \
  --query 'DBInstances[0].Endpoint.Address' --output text)
echo "DB_HOST=$DB_HOST"

# ------------------------------------------------- 5) Cargar esquema + datos
# OJO: esto NO se puede hacer desde CloudShell. RDS se crea con
# --no-publicly-accessible (a propósito, lo pide la pauta), así que su
# endpoint solo resuelve a una IP PRIVADA de la VPC (algo como 172.31.x.x).
# CloudShell corre afuera de la VPC: abrir el security group a la IP de
# CloudShell no sirve de nada porque no hay ninguna RUTA de red hacia esa
# IP privada (los security groups solo filtran tráfico que ya puede llegar,
# no crean conectividad). Por eso esto se hace contra el Jenkins (que SÍ
# vive dentro de la VPC) una vez que terminó de instalarse -- ver más abajo,
# dentro del propio user-data de Jenkins.
echo "== El esquema y los datos reales (db/init.sql) se cargan automáticamente"
echo "   desde el propio Jenkins (dentro de la VPC) una vez que arranca -- ver"
echo "   el resumen final para cómo confirmarlo."

# ------------------------------------------------- 6) Credenciales de AWS
echo "== Leyendo las credenciales de AWS de ESTA sesión (para precargarlas en Jenkins) =="
CREDS_JSON=$(curl -s -H "Authorization: $AWS_CONTAINER_AUTHORIZATION_TOKEN" "$AWS_CONTAINER_CREDENTIALS_FULL_URI" 2>/dev/null)
CRED_ACCESS_KEY=$(echo "$CREDS_JSON" | python3 -c "import json,sys; print(json.load(sys.stdin).get('AccessKeyId',''))" 2>/dev/null)
CRED_SECRET_KEY=$(echo "$CREDS_JSON" | python3 -c "import json,sys; print(json.load(sys.stdin).get('SecretAccessKey',''))" 2>/dev/null)
CRED_SESSION_TOKEN=$(echo "$CREDS_JSON" | python3 -c "import json,sys; print(json.load(sys.stdin).get('Token',''))" 2>/dev/null)
if [ -z "$CRED_ACCESS_KEY" ]; then
  echo "  AVISO: no pude leer credenciales de contenedor (¿no estás en CloudShell?)."
  echo "  Jenkins va a quedar con las 3 credenciales de AWS vacías -- cargalas a"
  echo "  mano siguiendo el README.md de esta carpeta."
fi

# ---------------------------------------------------- 7) Instancia de Jenkins
echo "== Buscando la AMI de Ubuntu 22.04 (Jenkins) =="
JENKINS_AMI=$(aws ssm get-parameters --region "$REGION" \
  --names /aws/service/canonical/ubuntu/server/22.04/stable/current/amd64/hvm/ebs-gp2/ami-id \
  --query 'Parameters[0].Value' --output text)
echo "JENKINS_AMI=$JENKINS_AMI"

PRIVATE_KEY_CONTENT=$(cat "$PEM_FILE" 2>/dev/null || echo "")

JENKINS_USERDATA_FILE=$(mktemp)
cat > "$JENKINS_USERDATA_FILE" <<USERDATA
#!/bin/bash
exec > >(tee /var/log/user-data.log) 2>&1
set -x

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y fontconfig openjdk-21-jre git curl unzip postgresql postgresql-contrib python3

# ---- Postgres LOCAL, solo para la base de pruebas del pipeline (globalSetup.ts)
systemctl enable --now postgresql
sudo -u postgres psql -v ON_ERROR_STOP=1 <<'SQL'
CREATE ROLE carta_test LOGIN PASSWORD 'jenkins_test_only_2026';
CREATE DATABASE carta_digital_test OWNER carta_test;
SQL

# ---- Esquema + datos reales en RDS (db/init.sql)
# Esto NO se puede hacer desde CloudShell (RDS es --no-publicly-accessible,
# su endpoint solo resuelve a una IP privada de la VPC) -- pero esta propia
# instancia SI vive dentro de la VPC y el security group de RDS ya le
# permite llegar por 5432, asi que se hace acá, apenas Postgres (el cliente
# psql) queda instalado.
git clone --branch "${GITHUB_BRANCH}" "${GITHUB_REPO}" /opt/carta-digital-bootstrap
YA_CARGADO=\$(PGPASSWORD="${RDS_MASTER_PASSWORD}" psql -h "${DB_HOST}" -U carta_admin -d postgres -tAc \
  "SELECT 1 FROM pg_database WHERE datname='carta_digital'" 2>/dev/null)
if [ "\$YA_CARGADO" = "1" ]; then
  echo "La base 'carta_digital' ya existia en RDS, no la recreo." >> /var/log/user-data.log
else
  PGPASSWORD="${RDS_MASTER_PASSWORD}" psql -h "${DB_HOST}" -U carta_admin -d postgres -v ON_ERROR_STOP=1 <<SQL
CREATE ROLE carta_app LOGIN PASSWORD '${DB_PASSWORD}';
GRANT carta_app TO carta_admin;
CREATE DATABASE carta_digital OWNER carta_app;
SQL
  PGPASSWORD="${DB_PASSWORD}" psql -h "${DB_HOST}" -U carta_app -d carta_digital -v ON_ERROR_STOP=1 \
    -f /opt/carta-digital-bootstrap/db/init.sql
  echo "Esquema + datos reales cargados en RDS." >> /var/log/user-data.log
fi

# ---- Node.js 20.x
curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt-get install -y nodejs

# ---- AWS CLI v2
curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o /tmp/awscliv2.zip
unzip -q /tmp/awscliv2.zip -d /tmp
/tmp/aws/install

# ---- OWASP Dependency-Check 13.0.0
curl -fsSL -o /tmp/dc.zip "https://github.com/dependency-check/DependencyCheck/releases/download/v13.0.0/dependency-check-13.0.0-release.zip"
unzip -q /tmp/dc.zip -d /opt
mv /opt/dependency-check /opt/dependency-check-13.0.0 2>/dev/null || true

# ---- Llave SSH para que Jenkins entre a las instancias de la app (deploy.sh)
mkdir -p /var/lib/jenkins-ssh
cat > /var/lib/jenkins-ssh/prod-server-ssh.pem <<'SSHKEY'
${PRIVATE_KEY_CONTENT}
SSHKEY
chmod 600 /var/lib/jenkins-ssh/prod-server-ssh.pem

# ---- Jenkins (repo oficial). La llave de firma del repo la rota Jenkins
# de tanto en tanto (ej. "jenkins.io-2023.key" quedo obsoleta); en vez de
# fijar un año a mano, se detecta el key ID REAL con el que esta firmado
# el Release del repo ahora mismo, y se trae esa llave puntual desde el
# keyserver de Ubuntu -- no depende de que adivinemos bien la URL del año.
mkdir -p /usr/share/keyrings
JENKINS_KEYID=\$(curl -fsSL https://pkg.jenkins.io/debian-stable/binary/Release.gpg \
  | gpg --list-packets 2>/dev/null | grep -oE "issuer key ID [0-9A-F]+" | head -1 | awk '{print \$NF}')
curl -fsSL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x\${JENKINS_KEYID}&options=mr" \
  | gpg --batch --no-tty --yes --dearmor -o /usr/share/keyrings/jenkins-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/jenkins-keyring.gpg] https://pkg.jenkins.io/debian-stable binary/" \
  | tee /etc/apt/sources.list.d/jenkins.list >/dev/null
apt-get update -y
apt-get install -y jenkins
systemctl stop jenkins

JENKINS_WAR=/usr/share/java/jenkins.war
JENKINS_VERSION=\$(java -jar "\$JENKINS_WAR" --version)

# Evita que arranque el asistente de instalación (ya lo dejamos configurado
# por Groovy mas abajo).
mkdir -p /var/lib/jenkins
echo "\$JENKINS_VERSION" > /var/lib/jenkins/jenkins.install.InstallUtil.lastExecVersion
echo "\$JENKINS_VERSION" > /var/lib/jenkins/jenkins.install.UpgradeWizard.state
mkdir -p /etc/systemd/system/jenkins.service.d
cat > /etc/systemd/system/jenkins.service.d/override.conf <<'OVERRIDE'
[Service]
Environment="JAVA_OPTS=-Djenkins.install.runSetupWizard=false"
OVERRIDE
systemctl daemon-reload

# ---- Plugins (Plugin Installation Manager Tool oficial de Jenkins -- se
# resuelve la URL de la ULTIMA release via la API de GitHub en vez de fijar
# un numero de version a mano, que podria dejar de existir con el tiempo).
PLUGIN_MGR_URL=\$(curl -fsSL https://api.github.com/repos/jenkinsci/plugin-installation-manager-tool/releases/latest \
  | grep "browser_download_url.*\\.jar\\"" | head -1 | cut -d '"' -f4)
if [ -z "\$PLUGIN_MGR_URL" ]; then
  # La API de GitHub a veces da rate-limit (60 req/hora sin autenticar,
  # compartido por toda la IP del Lab) -- si pasa, se cae a una version fija
  # conocida en vez de dejar todo el script sin plugins.
  PLUGIN_MGR_URL="https://github.com/jenkinsci/plugin-installation-manager-tool/releases/download/2.17.0/jenkins-plugin-manager-2.17.0.jar"
fi
curl -fsSL -o /opt/jenkins-plugin-manager.jar "\$PLUGIN_MGR_URL"
java -jar /opt/jenkins-plugin-manager.jar --war "\$JENKINS_WAR" \
  --plugins git workflow-aggregator ssh-agent ssh-credentials plain-credentials credentials-binding timestamper \
  --plugin-download-directory /var/lib/jenkins/plugins

# ---- Scripts de arranque (crean el admin, las 6 credenciales y el job)
mkdir -p /var/lib/jenkins/init.groovy.d

cat > /var/lib/jenkins/init.groovy.d/01-security.groovy <<'GROOVY'
import jenkins.model.*
import hudson.security.*

def instance = Jenkins.get()
def realm = new HudsonPrivateSecurityRealm(false)
realm.createAccount("${JENKINS_ADMIN_USER}", "${JENKINS_ADMIN_PASSWORD}")
instance.setSecurityRealm(realm)

def strategy = new FullControlOnceLoggedInAuthorizationStrategy()
strategy.setAllowAnonymousRead(false)
instance.setAuthorizationStrategy(strategy)
instance.save()
GROOVY

cat > /var/lib/jenkins/init.groovy.d/02-credentials.groovy <<'GROOVY'
import jenkins.model.*
import com.cloudbees.plugins.credentials.*
import com.cloudbees.plugins.credentials.domains.*
import com.cloudbees.plugins.credentials.impl.*
import org.jenkinsci.plugins.plaincredentials.impl.StringCredentialsImpl
import com.cloudbees.jenkins.plugins.sshcredentials.impl.BasicSSHUserPrivateKey

def store = Jenkins.get().getExtensionList(
  'com.cloudbees.plugins.credentials.SystemCredentialsProvider')[0].getStore()

def addSecret = { id, desc, secret ->
  if (com.cloudbees.plugins.credentials.CredentialsProvider.lookupCredentials(
        StringCredentialsImpl.class, Jenkins.get(), null, null
      ).find { it.id == id } == null) {
    store.addCredentials(Domain.global(),
      new StringCredentialsImpl(CredentialsScope.GLOBAL, id, desc, hudson.util.Secret.fromString(secret)))
  }
}

addSecret("aws-access-key-id", "AWS Access Key (temporal, Learner Lab -- refrescar cuando venza)", "${CRED_ACCESS_KEY}")
addSecret("aws-secret-access-key", "AWS Secret Key (temporal, Learner Lab)", "${CRED_SECRET_KEY}")
addSecret("aws-session-token", "AWS Session Token (temporal, Learner Lab)", "${CRED_SESSION_TOKEN}")
addSecret("rds-db-host", "Endpoint de RDS", "${DB_HOST}")
addSecret("rds-db-password", "Password de carta_app en RDS", "${DB_PASSWORD}")
addSecret("carta-session-secret", "SESSION_SECRET de la app", "${SESSION_SECRET}")

def sshId = "prod-server-ssh"
if (com.cloudbees.plugins.credentials.CredentialsProvider.lookupCredentials(
      BasicSSHUserPrivateKey.class, Jenkins.get(), null, null
    ).find { it.id == sshId } == null) {
  def keyFile = new File("/var/lib/jenkins-ssh/prod-server-ssh.pem")
  def keySource = new BasicSSHUserPrivateKey.DirectEntryPrivateKeySource(keyFile.text)
  def sshCred = new BasicSSHUserPrivateKey(CredentialsScope.GLOBAL, sshId, "ec2-user", keySource, "",
    "Llave SSH hacia las instancias de la app (deploy.sh)")
  store.addCredentials(Domain.global(), sshCred)
}
GROOVY

cat > /var/lib/jenkins/init.groovy.d/03-job.groovy <<'GROOVY'
import jenkins.model.*
import org.jenkinsci.plugins.workflow.job.WorkflowJob
import org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition
import hudson.plugins.git.GitSCM
import hudson.plugins.git.BranchSpec
import hudson.triggers.SCMTrigger

def instance = Jenkins.get()
def jobName = "carta-digital-pipeline"
if (instance.getItem(jobName) == null) {
  def job = instance.createProject(WorkflowJob.class, jobName)
  def scm = new GitSCM("${GITHUB_REPO}")
  scm.branches = [new BranchSpec("*/${GITHUB_BRANCH}")]
  def flow = new CpsScmFlowDefinition(scm, "Jenkinsfile")
  flow.setLightweight(true)
  job.setDefinition(flow)
  job.addTrigger(new SCMTrigger("H/2 * * * *"))
  job.save()
}
GROOVY

chown -R jenkins:jenkins /var/lib/jenkins

cat >> /etc/environment <<ENVEOF
DEPENDENCY_CHECK_HOME=/opt/dependency-check-13.0.0
ENVEOF

systemctl enable jenkins
systemctl start jenkins

echo "user-data terminado" > /var/log/user-data.done
USERDATA

echo "== Lanzando la instancia de Jenkins ($JENKINS_INSTANCE_TYPE) =="
JENKINS_SUBNET="${SUBNET_ARRAY[0]}"
EXISTING_JENKINS=$(aws ec2 describe-instances --region "$REGION" \
  --filters "Name=tag:Name,Values=jenkins-ec2" "Name=instance-state-name,Values=pending,running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text 2>/dev/null)
if [ "$EXISTING_JENKINS" != "None" ] && [ -n "$EXISTING_JENKINS" ]; then
  echo "  (ya hay una instancia 'jenkins-ec2' corriendo: $EXISTING_JENKINS, no creo otra)"
  JENKINS_INSTANCE_ID="$EXISTING_JENKINS"
else
  JENKINS_INSTANCE_ID=$(aws ec2 run-instances --region "$REGION" \
    --image-id "$JENKINS_AMI" --instance-type "$JENKINS_INSTANCE_TYPE" \
    --key-name "$KEY_NAME" --security-group-ids "$JENKINS_SG_ID" --subnet-id "$JENKINS_SUBNET" \
    --associate-public-ip-address \
    --block-device-mappings 'DeviceName=/dev/sda1,Ebs={VolumeSize=20,VolumeType=gp3}' \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=jenkins-ec2}]' \
    --user-data "file://$JENKINS_USERDATA_FILE" \
    --query 'Instances[0].InstanceId' --output text)
fi
rm -f "$JENKINS_USERDATA_FILE"
echo "JENKINS_INSTANCE_ID=$JENKINS_INSTANCE_ID"

echo "  Esperando a que la instancia esté 'running' (el software adentro tarda"
echo "  varios minutos más en terminar de instalarse -- no te quedes esperando"
echo "  acá, seguí leyendo el resto del script)..."
aws ec2 wait instance-running --region "$REGION" --instance-ids "$JENKINS_INSTANCE_ID"
JENKINS_IP=$(aws ec2 describe-instances --region "$REGION" --instance-ids "$JENKINS_INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
echo "JENKINS_IP=$JENKINS_IP"

# ------------------------------------------------- 8) ALB + ASG (app)
echo "== Buscando la AMI de Amazon Linux 2023 (instancias de la app) =="
APP_AMI=$(aws ssm get-parameters --region "$REGION" \
  --names /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query 'Parameters[0].Value' --output text)
echo "APP_AMI=$APP_AMI"

echo "== Target Group (HTTP:80, healthcheck /health) =="
TG_ARN=$(aws elbv2 describe-target-groups --region "$REGION" --names "${NAME_PREFIX}-tg" \
  --query 'TargetGroups[0].TargetGroupArn' --output text 2>/dev/null || echo "None")
if [ "$TG_ARN" = "None" ] || [ -z "$TG_ARN" ]; then
  TG_ARN=$(aws elbv2 create-target-group --region "$REGION" \
    --name "${NAME_PREFIX}-tg" --protocol HTTP --port 80 --vpc-id "$VPC_ID" \
    --health-check-path /health --health-check-interval-seconds 15 \
    --healthy-threshold-count 2 --unhealthy-threshold-count 3 --target-type instance \
    --query 'TargetGroups[0].TargetGroupArn' --output text)
fi
echo "TG_ARN=$TG_ARN"

echo "== Application Load Balancer =="
ALB_ARN=$(aws elbv2 describe-load-balancers --region "$REGION" --names "${NAME_PREFIX}-alb" \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text 2>/dev/null || echo "None")
if [ "$ALB_ARN" = "None" ] || [ -z "$ALB_ARN" ]; then
  ALB_ARN=$(aws elbv2 create-load-balancer --region "$REGION" \
    --name "${NAME_PREFIX}-alb" --subnets "${SUBNET_ARRAY[@]}" \
    --security-groups "$ALB_SG_ID" --scheme internet-facing --type application \
    --query 'LoadBalancers[0].LoadBalancerArn' --output text)
fi
ALB_DNS=$(aws elbv2 describe-load-balancers --region "$REGION" --load-balancer-arns "$ALB_ARN" \
  --query 'LoadBalancers[0].DNSName' --output text)
echo "ALB_DNS=$ALB_DNS"

aws elbv2 create-listener --region "$REGION" --load-balancer-arn "$ALB_ARN" \
  --protocol HTTP --port 80 --default-actions Type=forward,TargetGroupArn="$TG_ARN" 2>/dev/null || \
  echo "  (el listener HTTP:80 ya existía, sigo)"

echo "== Launch Template (user-data arma el contenedor de la app al arrancar) =="
APP_USERDATA_FILE=$(mktemp)
cat > "$APP_USERDATA_FILE" <<USERDATA
#!/bin/bash
set -e
dnf install -y docker git
systemctl enable --now docker
mkdir -p /usr/local/lib/docker/cli-plugins
curl -sL "https://github.com/docker/compose/releases/download/v2.29.7/docker-compose-linux-\$(uname -m)" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose
rm -rf /opt/carta-digital
git clone --branch "$GITHUB_BRANCH" "$GITHUB_REPO" /opt/carta-digital
cd /opt/carta-digital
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
APP_VERSION=$GITHUB_BRANCH
ENVEOF
touch .env.dev .env.qa
docker compose up -d --build app-prod
USERDATA

LT_NAME="${NAME_PREFIX}-lt"
LT_DATA=$(cat <<JSON
{
  "ImageId": "$APP_AMI",
  "InstanceType": "$APP_INSTANCE_TYPE",
  "KeyName": "$KEY_NAME",
  "SecurityGroupIds": ["$APP_SG_ID"],
  "UserData": "$(base64 -w0 "$APP_USERDATA_FILE")"
}
JSON
)
if aws ec2 describe-launch-templates --region "$REGION" --launch-template-names "$LT_NAME" >/dev/null 2>&1; then
  aws ec2 create-launch-template-version --region "$REGION" --launch-template-name "$LT_NAME" \
    --launch-template-data "$LT_DATA" --source-version '$Latest' >/dev/null
  aws ec2 modify-launch-template --region "$REGION" --launch-template-name "$LT_NAME" \
    --default-version '$Latest' >/dev/null
else
  aws ec2 create-launch-template --region "$REGION" --launch-template-name "$LT_NAME" \
    --launch-template-data "$LT_DATA" >/dev/null
fi
rm -f "$APP_USERDATA_FILE"
echo "Launch Template listo: $LT_NAME"

echo "== Auto Scaling Group (min 1 / deseadas 2 / max 4) =="
ASG_NAME="${NAME_PREFIX}-asg"
if aws autoscaling describe-auto-scaling-groups --region "$REGION" --auto-scaling-group-names "$ASG_NAME" \
    --query 'AutoScalingGroups[0].AutoScalingGroupName' --output text 2>/dev/null | grep -q "$ASG_NAME"; then
  echo "  (el ASG ya existe, no lo recreo)"
else
  aws autoscaling create-auto-scaling-group --region "$REGION" \
    --auto-scaling-group-name "$ASG_NAME" \
    --launch-template "LaunchTemplateName=$LT_NAME,Version=\$Latest" \
    --min-size 1 --max-size 4 --desired-capacity 2 \
    --vpc-zone-identifier "$(IFS=,; echo "${SUBNET_ARRAY[*]}")" \
    --target-group-arns "$TG_ARN" \
    --health-check-type ELB --health-check-grace-period 600

  aws autoscaling put-scaling-policy --region "$REGION" \
    --auto-scaling-group-name "$ASG_NAME" \
    --policy-name "${NAME_PREFIX}-cpu-target-tracking" \
    --policy-type TargetTrackingScaling \
    --target-tracking-configuration '{
      "PredefinedMetricSpecification": {"PredefinedMetricType": "ASGAverageCPUUtilization"},
      "TargetValue": 50.0
    }' >/dev/null
fi

# ------------------------------------------------------------------- Resumen
{
  echo "============================================================================="
  echo " Carta Digital -- reconstrucción completa — $(date -u +"%Y-%m-%dT%H:%M:%SZ")"
  echo "============================================================================="
  echo ""
  echo "ALB_DNS (público de la app):      http://$ALB_DNS"
  echo "RDS endpoint:                     $DB_HOST"
  echo "Jenkins:                          http://$JENKINS_IP:8080"
  echo "Jenkins admin:                    $JENKINS_ADMIN_USER / $JENKINS_ADMIN_PASSWORD"
  echo "Key pair:                         $PEM_FILE  (usuario SSH: ec2-user para app, ubuntu para Jenkins)"
  echo ""
  echo "RDS_MASTER_PASSWORD (admin):      $RDS_MASTER_PASSWORD"
  echo "DB_PASSWORD (carta_app):          $DB_PASSWORD"
  echo "SESSION_SECRET:                   $SESSION_SECRET"
  echo ""
  echo "PENDIENTE A MANO:"
  echo "  1. Esperar ~5-10 min a que /var/log/user-data.done aparezca en Jenkins"
  echo "     (por SSH: ssh -i $PEM_FILE ubuntu@$JENKINS_IP 'cat /var/log/user-data.done')."
  echo "  2. Entrar a http://$JENKINS_IP:8080 con el admin de arriba y confirmar"
  echo "     que el job 'carta-digital-pipeline' y las 6 credenciales existen"
  echo "     (Manage Jenkins -> Credentials). Si el job no se creó solo, armalo a"
  echo "     mano (New Item -> Pipeline -> Pipeline script from SCM -> Git ->"
  echo "     $GITHUB_REPO -> rama $GITHUB_BRANCH -> Jenkinsfile -> Poll SCM H/2 * * * *)."
  echo "  3. Cambiar ORIGIN en cloudflare-worker/security-proxy.js a http://$ALB_DNS"
  echo "     y volver a pegarlo en el dashboard de Cloudflare."
  echo "  4. Lanzar el primer build en Jenkins (Build Now)."
  echo "  5. Las 3 credenciales de AWS son las que tenía ESTA sesión de CloudShell"
  echo "     al momento de correr el script -- van a vencer pronto. Para"
  echo "     refrescarlas, seguir el README.md de scripts/aws/."
  echo "============================================================================="
} | tee "$INFO_FILE"

echo ""
echo "Resumen guardado también en $INFO_FILE"
