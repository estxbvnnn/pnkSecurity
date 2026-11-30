// Pipeline de CI/CD (4ta entrega): Desarrollo -> QA -> filtro de seguridad -> Producción,
// igual al flujo descrito en clase: "si pasa, automáticamente se despliega a producción;
// si no, Jenkins rechaza el despliegue y notifica los problemas."
pipeline {
  agent any

  options {
    timestamps()
    disableConcurrentBuilds()
  }

  environment {
    DEPENDENCY_CHECK_HOME = '/opt/dependency-check-13.0.0'
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
      }
    }

    stage('Instalar dependencias') {
      steps {
        sh 'npm ci'
      }
    }

    stage('Build') {
      steps {
        sh 'npm run build'
      }
    }

    stage('QA: pruebas funcionales') {
      steps {
        sh 'npm test'
      }
      post {
        // Se conservan los resultados de las pruebas como evidencia (pauta
        // de la 4ta entrega), pasen o fallen -- "post always" corre igual
        // aunque "npm test" haya fallado el build. Sin el paso "junit"
        // (requiere el plugin JUnit, no instalado en este Jenkins) -- el
        // XML archivado como artefacto ya sirve como evidencia descargable.
        always {
          archiveArtifacts artifacts: 'test-results/junit.xml', allowEmptyArchive: true
        }
      }
    }

    stage('Seguridad: npm audit (filtro principal)') {
      steps {
        // Solo dependencias de producción: lo que realmente se despliega.
        // audit-level=high -> build falla si hay algo "high" o "critical".
        sh 'npm audit --omit=dev --audit-level=high'
      }
    }

    stage('Seguridad: OWASP Dependency-Check (MITRE/NVD)') {
      steps {
        withCredentials([string(credentialsId: 'nvd-api-key', variable: 'NVD_API_KEY')]) {
          // No bloquea el pipeline si falla (ver post/unstable abajo): el
          // filtro real es npm audit. Esta etapa deja el reporte real de
          // CVEs (base de datos de MITRE/NVD) como evidencia, sin arriesgar
          // el despliegue si NVD está lento/con rate-limit en esta instancia
          // de recursos reducidos.
          script {
            def resultado = sh(
              script: '''
                mkdir -p dependency-check-report
                export JAVA_OPTS="-Xmx384m"
                "$DEPENDENCY_CHECK_HOME"/bin/dependency-check.sh \
                  --project "carta-digital-node" \
                  --scan "package-lock.json" \
                  --format HTML --format JSON \
                  --out dependency-check-report \
                  --disableAssembly \
                  --nvdApiKey "$NVD_API_KEY" \
                  --failOnCVSS 9
              ''',
              returnStatus: true
            )
            if (resultado != 0) {
              unstable("OWASP Dependency-Check terminó con advertencias/errores (código ${resultado}) — revisar el reporte. No bloquea el despliegue; el filtro obligatorio es npm audit.")
            }
          }
        }
      }
      post {
        always {
          archiveArtifacts artifacts: 'dependency-check-report/**', allowEmptyArchive: true
        }
      }
    }

    stage('Despliegue a Producción') {
      // Este Job apunta siempre a la rama carta-digital-nodejs (configurado
      // en la definición del Job, ver create-job.groovy) — no es un job
      // Multibranch, así que no existe BRANCH_NAME para filtrar por "when".
      //
      // Producción vive detrás de un Load Balancer + Auto Scaling Group
      // (ver scripts/aws/). Jenkins invoca scripts/deploy.sh (el script
      // versionado que pide la pauta de la 4ta entrega), pasándole el
      // ambiente y la versión (el commit que se está construyendo). El
      // script reemplaza las instancias del ASG una por una, verificando
      // la salud y la versión real de cada una antes de seguir con la
      // siguiente, y devuelve un código de error si algo falla -- eso hace
      // fallar esta etapa (y el pipeline entero), no solo quedar en amarillo.
      //
      // Requiere que existan en Jenkins (Manage Jenkins → Credentials) los
      // "Secret text": aws-access-key-id, aws-secret-access-key,
      // aws-session-token (credenciales temporales del Learner Lab --
      // hay que refrescarlas cuando vencen), rds-db-host, rds-db-password
      // y carta-session-secret.
      steps {
        withCredentials([
          string(credentialsId: 'aws-access-key-id', variable: 'AWS_ACCESS_KEY_ID'),
          string(credentialsId: 'aws-secret-access-key', variable: 'AWS_SECRET_ACCESS_KEY'),
          string(credentialsId: 'aws-session-token', variable: 'AWS_SESSION_TOKEN'),
          string(credentialsId: 'rds-db-host', variable: 'DB_HOST'),
          string(credentialsId: 'rds-db-password', variable: 'DB_PASSWORD'),
          string(credentialsId: 'carta-session-secret', variable: 'SESSION_SECRET'),
        ]) {
          sh '''
            echo "DIAGNOSTICO (se saca despues): largo DB_HOST=${#DB_HOST} DB_PASSWORD=${#DB_PASSWORD} SESSION_SECRET=${#SESSION_SECRET}"
            chmod +x scripts/deploy.sh
            ./scripts/deploy.sh produccion "$GIT_COMMIT"
          '''
        }
      }
    }
  }

  post {
    success {
      echo "Pipeline OK — versión ${env.GIT_COMMIT} desplegada y verificada en Producción."
    }
    unstable {
      echo "Pipeline con advertencias (ver OWASP Dependency-Check) — se desplegó igual porque el filtro obligatorio (npm audit) pasó."
    }
    failure {
      echo "Pipeline FALLÓ (QA o npm audit) — NO se despliega a Producción. Revisar los logs de la etapa que falló."
    }
  }
}
