#!/bin/bash
# =============================================================================
# Carta Digital — instala/reinstala Jenkins en una instancia ya lanzada por
# bootstrap-full.sh cuyo user-data falló en el paso de Jenkins (ej. por una
# rotación de la llave GPG del repo oficial, ya corregida en bootstrap-full.sh
# pero no en instancias lanzadas ANTES de esa corrección).
#
# Corré esto POR SSH, directo en la instancia de Jenkins (no en CloudShell):
#   ssh -i ~/carta-digital-key.pem ubuntu@<IP-del-Jenkins>
#   git clone --branch carta-digital-nodejs --single-branch \
#     https://github.com/estxbvnnn/pnkSecurity.git
#   sudo bash pnkSecurity/scripts/aws/fix-jenkins-install.sh
#
# Si los scripts de /var/lib/jenkins/init.groovy.d/ (admin, credenciales, job)
# ya existen -- bootstrap-full.sh los escribe ANTES de instalar Jenkins, así
# que sobreviven aunque la instalación en sí haya fallado -- se van a aplicar
# solos apenas Jenkins arranque bien por primera vez.
# =============================================================================
set -e

echo "== Llave GPG del repo de Jenkins (se detecta el key ID real, no se fija un año) =="
mkdir -p /usr/share/keyrings
JENKINS_KEYID=$(curl -fsSL https://pkg.jenkins.io/debian-stable/binary/Release.gpg \
  | gpg --list-packets 2>/dev/null | grep -oE "issuer key ID [0-9A-F]+" | head -1 | awk '{print $NF}')
echo "Key ID detectado: $JENKINS_KEYID"
curl -fsSL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x${JENKINS_KEYID}&options=mr" \
  | gpg --batch --no-tty --yes --dearmor -o /usr/share/keyrings/jenkins-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/jenkins-keyring.gpg] https://pkg.jenkins.io/debian-stable binary/" \
  | tee /etc/apt/sources.list.d/jenkins.list >/dev/null

echo "== Instalando Jenkins =="
apt-get update -y
apt-get install -y jenkins
systemctl stop jenkins

JENKINS_WAR=/usr/share/java/jenkins.war
JENKINS_VERSION=$(java -jar "$JENKINS_WAR" --version)
mkdir -p /var/lib/jenkins
echo "$JENKINS_VERSION" > /var/lib/jenkins/jenkins.install.InstallUtil.lastExecVersion
echo "$JENKINS_VERSION" > /var/lib/jenkins/jenkins.install.UpgradeWizard.state
mkdir -p /etc/systemd/system/jenkins.service.d
cat > /etc/systemd/system/jenkins.service.d/override.conf <<'OVERRIDE'
[Service]
Environment="JAVA_OPTS=-Djenkins.install.runSetupWizard=false"
OVERRIDE
systemctl daemon-reload

echo "== Plugins =="
PLUGIN_MGR_URL=$(curl -fsSL https://api.github.com/repos/jenkinsci/plugin-installation-manager-tool/releases/latest \
  | grep "browser_download_url.*\.jar\"" | head -1 | cut -d '"' -f4)
if [ -z "$PLUGIN_MGR_URL" ]; then
  # La API de GitHub a veces da rate-limit (60 req/hora sin autenticar,
  # compartido por toda la IP del Lab) -- si pasa, se cae a una version fija
  # conocida en vez de dejar todo el script sin plugins.
  echo "  (no se pudo resolver la ultima version via la API de GitHub -- uso 2.17.0 como respaldo)"
  PLUGIN_MGR_URL="https://github.com/jenkinsci/plugin-installation-manager-tool/releases/download/2.17.0/jenkins-plugin-manager-2.17.0.jar"
fi
curl -fsSL -o /opt/jenkins-plugin-manager.jar "$PLUGIN_MGR_URL"
java -jar /opt/jenkins-plugin-manager.jar --war "$JENKINS_WAR" \
  --plugins git workflow-aggregator ssh-agent ssh-credentials plain-credentials credentials-binding timestamper \
  --plugin-download-directory /var/lib/jenkins/plugins

chown -R jenkins:jenkins /var/lib/jenkins

echo "== Arrancando Jenkins =="
systemctl enable jenkins
systemctl start jenkins
sleep 5
systemctl status jenkins --no-pager || true

echo ""
echo "============================================================================="
echo " LISTO. Si /var/lib/jenkins/init.groovy.d/*.groovy ya existía de antes, el"
echo " usuario admin, las 6 credenciales y el job 'carta-digital-pipeline' deberían"
echo " haberse creado solos en este arranque. Confirmalo entrando a"
echo " http://<IP-publica-de-esta-instancia>:8080"
echo "============================================================================="
