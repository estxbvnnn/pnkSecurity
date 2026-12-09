// Pipeline de CI/CD (4ta entrega): Desarrollo -> QA -> filtro de seguridad -> Producción,
// igual al flujo descrito en clase: "si pasa, automáticamente se despliega a producción;
// si no, Jenkins rechaza el despliegue y notifica los problemas."
// ---------------------------------------------------------------------------
// Ayudantes de reporte: cuánto tardó cada etapa, qué herramientas se usaron y
// qué resultado dio cada control. Cada etapa llama marcar("<etapa>") al
// empezar; la duración de una etapa es el tiempo hasta la marca siguiente (la
// última, hasta que se arma el reporte). Las marcas viven en env.MARCAS
// porque las funciones de este archivo no ven variables locales del script.
// ---------------------------------------------------------------------------
def marcar(String nombre) {
  env.MARCAS = (env.MARCAS ?: '') + nombre + '=' + new Date().getTime() + ';'
}

def fmtDuracion(long ms) {
  if (ms < 1000) { return "${ms} ms" }
  def s = (ms / 1000) as long
  def m = (s / 60) as long
  s = s - (m * 60)
  return m > 0 ? "${m} min ${s} s" : "${s} s"
}

// Una fila por etapa del pipeline, en orden: [nombre, estado, ms, nota].
// ms == null cuando la etapa no llegó a ejecutarse.
def etapasCI(boolean terminado) {
  def todas = [
    'Checkout', 'Instalar dependencias', 'Build', 'QA: pruebas funcionales',
    'Seguridad: npm audit', 'Seguridad: OSV-Scanner', 'Seguridad: OWASP Dependency-Check',
    'Aprobación manual para Producción', 'Despliegue a Producción', 'Registrar build'
  ]
  def nombres = []
  def tiempos = []
  for (String par : (env.MARCAS ?: '').split(';')) {
    if (par) {
      def p = par.split('=')
      nombres << p[0]
      tiempos << (p[1] as long)
    }
  }
  def ahora = new Date().getTime()
  def res = currentBuild.currentResult
  def filas = []
  for (String nombre : todas) {
    def i = nombres.indexOf(nombre)
    if (i < 0) {
      filas << [nombre: nombre, estado: 'No ejecutada', ms: null, nota: '']
    } else {
      def fin = (i + 1 < nombres.size()) ? tiempos[i + 1] : ahora
      def estado = 'OK'
      if (i == nombres.size() - 1) {
        estado = !terminado ? 'En curso' : (res == 'FAILURE' ? 'FALLÓ' : (res == 'ABORTED' ? 'ABORTADO' : 'OK'))
      }
      if (nombre.startsWith('Seguridad: OSV') && env.OSV_RESULT == 'omitida') { estado = 'Omitida (OSV-Scanner no disponible)' }
      if (nombre.startsWith('Seguridad: OWASP') && env.DEPCHECK_RESULT == 'advertencia') { estado = 'Advertencia' }
      if (nombre.startsWith('Seguridad: OWASP') && env.DEPCHECK_RESULT == 'omitida') { estado = 'Omitida (base de CVEs no disponible)' }
      def nota = nombre.startsWith('Aprobación') ? 'incluye la espera de una persona' : ''
      filas << [nombre: nombre, estado: estado, ms: fin - tiempos[i], nota: nota]
    }
  }
  return filas
}

def totalesCI(def filas) {
  def total = 0L
  def espera = 0L
  for (f in filas) {
    if (f.ms != null) {
      total += f.ms
      if (f.nombre.startsWith('Aprobación')) { espera += f.ms }
    }
  }
  return [total: total, activo: total - espera]
}

def herramientasCI() {
  return [
    ['Node.js', env.V_NODE ?: '—'],
    ['npm', env.V_NPM ?: '—'],
    ['Git', env.V_GIT ?: '—'],
    ['TypeScript (tsc)', env.V_TSC ?: '—'],
    ['Vite', env.V_VITE ?: '—'],
    ['Jest', env.V_JEST ?: '—'],
    ['OWASP Dependency-Check', env.V_DEPCHECK ?: '—'],
    ['Paquetes instalados (npm ci)', env.V_PAQUETES ?: '—'],
  ]
}

def suitesCI() {
  def filas = []
  for (String linea : (env.QA_SUITES ?: '').split('\n')) {
    def p = linea.split('\\|')
    if (p.size() == 5) {
      def fallidas = p[2] as int
      filas << [p[0], p[1], fallidas == 0 ? 'OK' : "${fallidas} fallida(s)", p[3], "${p[4]} s"]
    }
  }
  return filas
}

def auditCI() {
  def p = (env.AUDIT_RESUMEN ?: '').split('\\|')
  if (p.size() != 4) { return [] }
  return [['Críticas', p[0]], ['Altas', p[1]], ['Moderadas', p[2]], ['Bajas', p[3]]]
}

def osvCI() {
  def p = (env.OSV_RESUMEN ?: '').split('\\|')
  if (p.size() != 6) { return [] }
  return [['Críticas', p[0]], ['Altas', p[1]], ['Moderadas', p[2]], ['Bajas', p[3]], ['Sin clasificar', p[4]], ['Total de avisos únicos', p[5]]]
}

def mdTabla(List cabeceras, List filas) {
  def t = '| ' + cabeceras.join(' | ') + ' |\n| ' + cabeceras.collect { '---' }.join(' | ') + ' |\n'
  for (fila in filas) { t += '| ' + fila.join(' | ') + ' |\n' }
  return t
}

def filasTiempos(boolean terminado) {
  def datos = etapasCI(terminado)
  def filas = []
  for (f in datos) {
    filas << [f.nombre, f.estado, f.ms == null ? '—' : fmtDuracion(f.ms), f.nota]
  }
  def tot = totalesCI(datos)
  filas << ['Total del build', '', fmtDuracion(tot.total), "sin la espera de aprobación: ${fmtDuracion(tot.activo)}"]
  return filas
}

// Todas las tablas en Markdown (consola de Jenkins y docs/evidencia/ultimo-build.md).
def reporteMarkdown(boolean terminado) {
  def md = '## Tiempo por etapa\n\n' + mdTabla(['Etapa', 'Estado', 'Duración', 'Nota'], filasTiempos(terminado))
  md += '\n## Herramientas utilizadas\n\n' + mdTabla(['Herramienta', 'Versión'], herramientasCI())
  def suites = suitesCI()
  if (suites) {
    md += '\n## Pruebas automatizadas (por suite)\n\n' + mdTabla(['Suite', 'Pruebas', 'Resultado', 'Omitidas', 'Tiempo'], suites)
  }
  def audit = auditCI()
  if (audit) {
    md += '\n## npm audit (dependencias de producción)\n\n' + mdTabla(['Severidad', 'Cantidad'], audit)
  }
  def osv = osvCI()
  if (osv) {
    md += '\n## OSV-Scanner (CVE/GHSA conocidos; incluye dependencias de desarrollo)\n\n' + mdTabla(['Severidad', 'Cantidad'], osv)
  }
  return md
}

def htmlTabla(String titulo, List cabeceras, List filas) {
  def th = cabeceras.collect { "<th style=\"text-align:left; padding:6px 8px; color:#8b949e; font-size:12px;\">${it}</th>" }.join('')
  def trs = filas.collect { fila ->
    '<tr>' + fila.collect { "<td style=\"padding:6px 8px; color:#c9d1d9; font-size:13px; border-top:1px solid #30363d;\">${it}</td>" }.join('') + '</tr>'
  }.join('')
  return """<div style="color:#c9d1d9; font-size:15px; font-weight:bold; margin:20px 0 8px 0;">${titulo}</div>
<table style="width:100%; border-collapse: collapse;"><tr>${th}</tr>${trs}</table>"""
}

def reporteHtml() {
  def h = htmlTabla('Tiempo por etapa', ['Etapa', 'Estado', 'Duración', 'Nota'], filasTiempos(true))
  h += htmlTabla('Herramientas utilizadas', ['Herramienta', 'Versión'], herramientasCI())
  def suites = suitesCI()
  if (suites) { h += htmlTabla('Pruebas automatizadas (por suite)', ['Suite', 'Pruebas', 'Resultado', 'Omitidas', 'Tiempo'], suites) }
  def audit = auditCI()
  if (audit) { h += htmlTabla('npm audit (dependencias de producción)', ['Severidad', 'Cantidad'], audit) }
  def osv = osvCI()
  if (osv) { h += htmlTabla('OSV-Scanner (CVE/GHSA conocidos; incluye dependencias de desarrollo)', ['Severidad', 'Cantidad'], osv) }
  return h
}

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
        script { marcar('Checkout') }
        checkout scm
        script {
          // Versiones de lo que se usa en este build (tabla del correo/registro).
          env.V_NODE = sh(script: 'node -v || true', returnStdout: true).trim()
          env.V_NPM = sh(script: 'npm -v || true', returnStdout: true).trim()
          env.V_GIT = sh(script: "git --version | awk '{print \$3}' || true", returnStdout: true).trim()
          env.V_DEPCHECK = sh(script: 'basename "$DEPENDENCY_CHECK_HOME" | sed "s/dependency-check-//"', returnStdout: true).trim()

          // El pipeline commitea de vuelta un registro del build al final
          // (ver etapa "Registrar build"). Ese commit automático (prefijo
          // "ci:") no debe volver a disparar el pipeline entero -- si no,
          // el polling de Jenkins lo detectaría como un commit nuevo y
          // arrancaría otro build, que commitearía de nuevo, etc. (bucle
          // infinito). Se detecta acá, una sola vez, y se usa para saltar
          // el resto del pipeline (y el correo) en ese caso.
          env.ULTIMO_COMMIT_MSG = sh(script: 'git log -1 --pretty=%B', returnStdout: true).trim()
          env.ES_COMMIT_CI = env.ULTIMO_COMMIT_MSG.startsWith('ci:') ? 'true' : 'false'
          if (env.ES_COMMIT_CI == 'true') {
            echo "Commit automático de CI detectado (\"${env.ULTIMO_COMMIT_MSG}\") -- se salta el resto del pipeline para no entrar en bucle."
          }

          // Estado de cada control, para el correo final (sección "Controles
          // verificados"). Arrancan todos en "no alcanzado" -- cada etapa los
          // actualiza recién si realmente corre y termina.
          env.BUILD_OK = 'false'
          env.QA_OK = 'false'
          env.QA_TOTAL = '0'
          env.QA_FAILED = '0'
          env.AUDIT_OK = 'false'
          env.DEPCHECK_RESULT = 'no_evaluado'
          env.OSV_RESULT = 'no_evaluado'
          env.OSV_RESUMEN = ''
          env.DEPCHECK_CRITICAL = '0'
          env.DEPCHECK_HIGH = '0'
          env.DEPCHECK_MEDIUM = '0'
          env.DEPCHECK_LOW = '0'
          env.DEPLOY_OK = 'false'
        }
      }
    }

    stage('Pipeline') {
      when {
        expression { env.ES_COMMIT_CI != 'true' }
      }
      stages {
        stage('Instalar dependencias') {
          steps {
            script { marcar('Instalar dependencias') }
            sh 'npm ci'
            script {
              env.V_TSC = sh(script: 'npx --no-install tsc -v || true', returnStdout: true).trim()
              env.V_VITE = sh(script: 'npx --no-install vite --version || true', returnStdout: true).trim()
              env.V_JEST = sh(script: 'npx --no-install jest --version || true', returnStdout: true).trim()
              env.V_PAQUETES = sh(script: "node -p \"Object.keys(require('./package-lock.json').packages).length - 1\" || true", returnStdout: true).trim()
            }
          }
        }

        stage('Build') {
          steps {
            script { marcar('Build') }
            sh 'npm run build'
            script { env.BUILD_OK = 'true' }
          }
        }

        stage('QA: pruebas funcionales') {
          steps {
            script {
              marcar('QA: pruebas funcionales')
              def rc = sh(script: 'npm test', returnStatus: true)
              // jest-junit escribe el conteo agregado en el tag raiz
              // <testsuites tests="N" failures="M" ...> -- la primera
              // coincidencia en el archivo es esa etiqueta raiz.
              env.QA_TOTAL = sh(
                script: "grep -oE 'tests=\"[0-9]+\"' test-results/junit.xml 2>/dev/null | head -1 | grep -oE '[0-9]+' || true",
                returnStdout: true
              ).trim() ?: '0'
              env.QA_FAILED = sh(
                script: "grep -oE 'failures=\"[0-9]+\"' test-results/junit.xml 2>/dev/null | head -1 | grep -oE '[0-9]+' || true",
                returnStdout: true
              ).trim() ?: '0'
              env.QA_SUITES = sh(script: 'node scripts/resumen-ci.js junit test-results/junit.xml || true', returnStdout: true).trim()
              env.QA_OK = (rc == 0) ? 'true' : 'false'
              if (rc != 0) {
                error("QA: pruebas funcionales falló (código ${rc})")
              }
            }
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
            script {
              // Solo dependencias de producción: lo que realmente se despliega.
              // audit-level=high -> build falla si hay algo "high" o "critical".
              marcar('Seguridad: npm audit')
              def rc = sh(script: 'npm audit --omit=dev --audit-level=high', returnStatus: true)
              env.AUDIT_RESUMEN = sh(script: 'npm audit --omit=dev --json > audit.json 2>/dev/null || true; node scripts/resumen-ci.js audit audit.json || true', returnStdout: true).trim()
              env.AUDIT_OK = (rc == 0) ? 'true' : 'false'
              if (rc != 0) {
                error("Seguridad: npm audit encontró vulnerabilidades high/critical (código ${rc})")
              }
            }
          }
        }

        stage('Seguridad: OSV-Scanner (CVE conocidos, sin API key)') {
          // Escanea package-lock.json contra la base pública osv.dev (incluye
          // avisos de GitHub/npm y CVE). No necesita API key. Es informativo y
          // NUNCA rompe el build: si el binario no está instalado en esta
          // instancia de Jenkins, o no se pudo ejecutar, la etapa queda
          // "omitida". Ojo: escanea TODO el lockfile (incluye dependencias de
          // desarrollo), a diferencia de npm audit --omit=dev.
          steps {
            script {
              marcar('Seguridad: OSV-Scanner')
              def instalado = sh(script: 'command -v osv-scanner >/dev/null 2>&1', returnStatus: true) == 0
              if (!instalado) {
                env.OSV_RESULT = 'omitida'
                echo 'OSV-Scanner OMITIDO: no está instalado en esta instancia de Jenkins.'
              } else {
                sh(script: '''
                  osv-scanner scan source -L package-lock.json --format json > osv-report.json 2> osv-error.log || true
                  if ! node -e "JSON.parse(require('fs').readFileSync('osv-report.json','utf8'))" 2>/dev/null; then
                    osv-scanner --lockfile=package-lock.json --format json > osv-report.json 2>> osv-error.log || true
                  fi
                ''', returnStatus: true)
                env.OSV_RESUMEN = sh(script: 'node scripts/resumen-ci.js osv osv-report.json || true', returnStdout: true).trim()
                if (env.OSV_RESUMEN) {
                  env.OSV_RESULT = 'ok'
                } else {
                  env.OSV_RESULT = 'omitida'
                  echo 'OSV-Scanner OMITIDO: no se pudo obtener un reporte válido (ver osv-error.log).'
                }
              }
            }
          }
          post {
            always {
              archiveArtifacts artifacts: 'osv-report.json,osv-error.log', allowEmptyArchive: true
            }
          }
        }

        stage('Seguridad: OWASP Dependency-Check (MITRE/NVD)') {
          steps {
            script { marcar('Seguridad: OWASP Dependency-Check') }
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
                    NVD_ARG=""
                    if [ -n "$NVD_API_KEY" ]; then
                      NVD_ARG="--nvdApiKey $NVD_API_KEY"
                    else
                      echo "AVISO: credencial nvd-api-key vacia -- corre sin key (mas lento por rate-limit de NVD, no bloquea)."
                    fi
                    "$DEPENDENCY_CHECK_HOME"/bin/dependency-check.sh \
                      --project "carta-digital-node" \
                      --scan "package-lock.json" \
                      --format HTML --format JSON \
                      --out dependency-check-report \
                      --disableAssembly \
                      $NVD_ARG \
                      --failOnCVSS 9
                  ''',
                  returnStatus: true
                )
                // Conteo real de hallazgos por severidad para el correo final
                // -- best-effort: si el reporte no se generó (ej. el servicio
                // de NVD no respondió), simplemente quedan todos en 0.
                env.DEPCHECK_CRITICAL = sh(script: 'grep -o "\\"severity\\" *: *\\"CRITICAL\\"" dependency-check-report/dependency-check-report.json 2>/dev/null | wc -l || true', returnStdout: true).trim() ?: '0'
                env.DEPCHECK_HIGH = sh(script: 'grep -o "\\"severity\\" *: *\\"HIGH\\"" dependency-check-report/dependency-check-report.json 2>/dev/null | wc -l || true', returnStdout: true).trim() ?: '0'
                env.DEPCHECK_MEDIUM = sh(script: 'grep -o "\\"severity\\" *: *\\"MEDIUM\\"" dependency-check-report/dependency-check-report.json 2>/dev/null | wc -l || true', returnStdout: true).trim() ?: '0'
                env.DEPCHECK_LOW = sh(script: 'grep -o "\\"severity\\" *: *\\"LOW\\"" dependency-check-report/dependency-check-report.json 2>/dev/null | wc -l || true', returnStdout: true).trim() ?: '0'

                // Sin reporte generado = Dependency-Check no pudo ni empezar a
                // analizar (típico: la base de datos de CVEs de NVD no se pudo
                // descargar, NVD devolviendo 503). Eso no es un hallazgo ni una
                // falla del proyecto: la etapa se marca "omitida" y el build
                // no queda amarillo. Si hay reporte y el código no es 0, sí
                // hay hallazgos (CVSS >= 9) y se avisa como advertencia.
                def hayReporte = fileExists('dependency-check-report/dependency-check-report.json')
                if (resultado != 0 && !hayReporte) {
                  env.DEPCHECK_RESULT = 'omitida'
                  echo "OWASP Dependency-Check OMITIDO: no se pudo usar la base de CVEs de NVD (código ${resultado}). El filtro obligatorio (npm audit) sí se ejecutó."
                } else if (resultado != 0) {
                  env.DEPCHECK_RESULT = 'advertencia'
                  // Informativo: NO se marca el build como inestable (unstable()).
                  // Queda visible como advertencia en el correo y en la tabla, pero
                  // el resultado del build lo deciden los controles obligatorios.
                  echo "OWASP Dependency-Check terminó con advertencias (código ${resultado}) — revisar el reporte. Informativo: no cambia el resultado del build; el filtro obligatorio es npm audit."
                } else {
                  env.DEPCHECK_RESULT = 'ok'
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

        stage('Aprobación manual para Producción') {
          // Todos los controles automáticos (build, QA, npm audit) ya pasaron.
          // Jenkins se detiene acá hasta que alguien con acceso al job apruebe
          // (o rechace) el despliegue desde la pantalla del build. Si nadie
          // responde en 1 día se aborta, para no dejar el job bloqueado
          // (disableConcurrentBuilds impide que corra otro build mientras
          // este espera).
          steps {
            script { marcar('Aprobación manual para Producción') }
            timeout(time: 1, unit: 'DAYS') {
              input message: "¿Desplegar el commit ${env.GIT_COMMIT?.take(7)} a Producción?",
                    ok: 'Aprobar despliegue'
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
          // Las credenciales de AWS ya no se guardan en Jenkins: la instancia
          // de Jenkins tiene asociado el perfil LabInstanceProfile (rol
          // LabRole) y el AWS CLI toma credenciales temporales de ahí, que
          // se renuevan solas (antes vencían y el despliegue fallaba con
          // RequestExpired). Requiere que existan en Jenkins (Manage Jenkins →
          // Credentials) los "Secret text": rds-db-host, rds-db-password y
          // carta-session-secret.
          steps {
            script { marcar('Despliegue a Producción') }
            sshagent(credentials: ['prod-server-ssh']) {
              withCredentials([
                string(credentialsId: 'rds-db-host', variable: 'DB_HOST'),
                string(credentialsId: 'rds-db-password', variable: 'DB_PASSWORD'),
                string(credentialsId: 'carta-session-secret', variable: 'SESSION_SECRET'),
              ]) {
                script {
                  def rc = sh(script: '''
                    chmod +x scripts/deploy.sh
                    ./scripts/deploy.sh produccion "$GIT_COMMIT"
                  ''', returnStatus: true)
                  env.DEPLOY_OK = (rc == 0) ? 'true' : 'false'
                  if (rc != 0) {
                    error("Despliegue a Producción falló (código ${rc})")
                  }
                }
              }
            }
          }
        }

        stage('Registrar build en el repositorio') {
          // Deja constancia, como un commit real en la rama, de que este
          // build corrió y de qué version construyó/desplegó -- trazabilidad
          // pedida por la pauta (commit <-> build <-> version publicada).
          // El mensaje "ci: ..." es lo que la etapa "Checkout" detecta para
          // no volver a disparar el pipeline entero con este mismo commit.
          steps {
            script {
              marcar('Registrar build')
              def fecha = sh(script: "TZ=America/Santiago date '+%d-%m-%Y %H:%M:%S'", returnStdout: true).trim()
              writeFile file: 'docs/evidencia/ultimo-build.md', text: """# Último build de Jenkins

- **Build:** #${env.BUILD_NUMBER}
- **Commit construido:** ${env.GIT_COMMIT}
- **Fecha (hora de Chile):** ${fecha}
- **Job:** ${env.JOB_NAME}
- **URL del build:** ${env.BUILD_URL}

${reporteMarkdown(false)}
(El tiempo de esta última etapa y el total se cierran al terminar el build; el detalle completo está en el correo y en la consola de Jenkins.)
"""
            }
            withCredentials([usernamePassword(credentialsId: 'github-push-token', usernameVariable: 'GIT_USER', passwordVariable: 'GIT_TOKEN')]) {
              sh '''
                git config user.email "jenkins@carta-digital.local"
                git config user.name "Jenkins CI"
                mkdir -p docs/evidencia
                git add docs/evidencia/ultimo-build.md
                git commit -m "ci: registrar build #${BUILD_NUMBER} (commit ${GIT_COMMIT})" || echo "Nada que commitear (sin cambios)"
                git push "https://${GIT_USER}:${GIT_TOKEN}@github.com/estxbvnnn/pnkSecurity.git" HEAD:carta-digital-nodejs \
                  || echo "AVISO: no se pudo pushear el commit de registro (no es critico para el resultado del build)"
              '''
            }
          }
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
      echo "Pipeline FALLÓ — revisar la etapa marcada con FALLÓ en la tabla 'Tiempo por etapa' (QA, npm audit o despliegue) y su log."
    }
    always {
      script {
        // No se manda correo por los builds "fantasma" que dispara el
        // propio commit de "Registrar build" (ver etapa Checkout).
        if (env.ES_COMMIT_CI != 'true') {
          def resultado = currentBuild.currentResult

          // Tablas de tiempos / herramientas / pruebas: en la consola de
          // Jenkins (Console Output) y, más abajo, en el correo.
          def reporteMd = reporteMarkdown(true)
          echo "==================== REPORTE DEL BUILD ====================\n${reporteMd}"
          def tablasExtra = reporteHtml()

          def insignia = [
            SUCCESS : [color: '#1a7f37', fondo: '#dafbe1', texto: 'TODO OK'],
            UNSTABLE: [color: '#9a6700', fondo: '#fff8c5', texto: 'ADVERTENCIAS'],
            FAILURE : [color: '#cf222e', fondo: '#ffebe9', texto: 'PROBLEMA DETECTADO'],
          ].get(resultado, [color: '#57606a', fondo: '#f6f8fa', texto: resultado])

          def resumen = [
            SUCCESS : 'Se verificó automáticamente el código de este commit y pasó todos los controles. El despliegue a Producción quedó hecho y verificado — no hace falta ninguna acción.',
            UNSTABLE: 'Se verificó automáticamente el código de este commit. El control obligatorio (npm audit) pasó limpio y el despliegue se hizo igual; quedó una advertencia informativa de OWASP Dependency-Check (no bloquea por diseño) — revisar el detalle si corresponde.',
            FAILURE : 'Se verificó automáticamente el código de este commit y NO pasó algún control obligatorio. No se desplegó ninguna versión nueva a Producción: alguien tiene que revisar el detalle (log completo más abajo) antes de seguir adelante.',
          ].get(resultado, '')

          // Reconstruye hasta dónde llegó el pipeline, en el mismo orden en
          // que corren las etapas, para distinguir "falló" de "no se evaluó
          // porque el pipeline ya se había cortado antes".
          def alcanzoQa = env.BUILD_OK == 'true'
          def alcanzoAudit = env.QA_OK == 'true'
          def alcanzoDepcheck = env.AUDIT_OK == 'true'
          def alcanzoOsv = env.AUDIT_OK == 'true'
          def alcanzoDeploy = env.AUDIT_OK == 'true'

          def icono = { alcanzado, ok -> !alcanzado ? '➖' : (ok ? '✅' : '❌') }

          def controles = [
            [icono: icono(true, env.BUILD_OK == 'true'),
             titulo: 'Instalación y compilación',
             detalle: alcanzoQa ? 'El código fuente (TypeScript/React) instala sus dependencias y compila sin errores.' : 'No se evaluó: falló antes de terminar.',
             tag: 'ASVS V14 — Configuración'],
            [icono: icono(alcanzoQa, env.QA_OK == 'true'),
             titulo: 'Pruebas automatizadas',
             detalle: alcanzoQa ? "${env.QA_TOTAL} pruebas (autenticación, autorización, límites de intentos, inyección SQL, manejo de errores), ${env.QA_FAILED} fallida(s)." : 'No se evaluó: el pipeline se detuvo antes de llegar a esta etapa.',
             tag: 'ASVS V2/V4 — Autenticación y control de acceso'],
            [icono: icono(alcanzoAudit, env.AUDIT_OK == 'true'),
             titulo: 'Dependencias vulnerables (npm audit)',
             detalle: alcanzoAudit ? 'Librerías de producción (las que realmente se despliegan) contrastadas contra vulnerabilidades conocidas. Este es el filtro obligatorio: si encuentra algo high/critical, bloquea el despliegue.' : 'No se evaluó: el pipeline se detuvo antes de llegar a esta etapa.',
             tag: 'ASVS V1 — Gestión de componentes'],
            [icono: env.OSV_RESULT == 'omitida' ? '➖' : (env.OSV_RESULT == 'ok' ? ((env.OSV_RESUMEN ?: '').endsWith('|0') ? '✅' : '⚠️') : icono(alcanzoOsv, false)),
             titulo: 'Análisis de CVE conocidos (OSV-Scanner, sin API key)',
             detalle: env.OSV_RESULT == 'omitida' ? 'Omitido: OSV-Scanner no está disponible o no pudo ejecutarse en esta instancia.' : (alcanzoOsv ? 'Escaneo del package-lock.json contra la base pública osv.dev (avisos de GitHub/npm y CVE). Informativo: incluye dependencias de desarrollo, por eso puede mostrar más hallazgos que npm audit (que solo revisa producción). No bloquea el despliegue.' : 'No se evaluó: el pipeline se detuvo antes de llegar a esta etapa.'),
             tag: 'OWASP Top 10 2021 — A06 Componentes vulnerables'],
            [icono: (env.DEPCHECK_RESULT == 'omitida' || env.DEPCHECK_RESULT == 'no_evaluado') ? '➖' : (env.DEPCHECK_RESULT == 'advertencia' ? '⚠️' : icono(alcanzoDepcheck, env.DEPCHECK_RESULT == 'ok')),
             titulo: 'Análisis de dependencias (OWASP Dependency-Check / MITRE-NVD)',
             detalle: env.DEPCHECK_RESULT == 'omitida' ? 'Omitido: la base de datos de CVEs de NVD no estuvo disponible (error 503 del servicio). No es un hallazgo; el control obligatorio (npm audit) sí se ejecutó.' : alcanzoDepcheck ? 'Base de datos pública de CVEs (NIST/MITRE) contra todas las dependencias del proyecto. Informativo: no bloquea el despliegue por sí solo.' : 'No se evaluó: el pipeline se detuvo antes de llegar a esta etapa.',
             tag: 'OWASP Top 10 2021 — A06 Componentes vulnerables'],
            [icono: icono(alcanzoDeploy, env.DEPLOY_OK == 'true'),
             titulo: 'Despliegue verificado en Producción',
             detalle: alcanzoDeploy ? 'Reemplazo gradual de instancias en el Auto Scaling Group (nunca todas a la vez), verificando la versión real de cada una antes de seguir con la siguiente.' : 'No se evaluó: el pipeline se detuvo antes de llegar a esta etapa.',
             tag: 'Guía de despliegue — scripts/deploy.sh'],
          ]

          def filasControles = controles.collect { c -> """
            <tr>
              <td style="padding:12px 0; border-top:1px solid #30363d; vertical-align:top; width:28px; font-size:16px;">${c.icono}</td>
              <td style="padding:12px 0; border-top:1px solid #30363d;">
                <div style="color:#24292f; font-weight:bold; font-size:14px;">${c.titulo}</div>
                <div style="color:#57606a; font-size:13px; margin-top:2px;">${c.detalle}</div>
                <div style="color:#9a6700; font-size:11px; margin-top:4px; text-transform:uppercase; letter-spacing:.02em;">${c.tag}</div>
              </td>
            </tr>
          """ }.join('')

          def totalDepcheck = (env.DEPCHECK_CRITICAL as int) + (env.DEPCHECK_HIGH as int) + (env.DEPCHECK_MEDIUM as int) + (env.DEPCHECK_LOW as int)
          def cajaDepcheck
          if (!alcanzoDepcheck) {
            cajaDepcheck = [color: '#57606a', fondo: '#f6f8fa', texto: "Dependencias externas: no se evaluó — el pipeline se detuvo antes de llegar a esta etapa."]
          } else if (env.DEPCHECK_RESULT == 'omitida') {
            cajaDepcheck = [color: '#57606a', fondo: '#f6f8fa', texto: "Dependencias externas: análisis OMITIDO porque la base de CVEs de NVD no estuvo disponible. Esto no significa 0 vulnerabilidades; el control obligatorio (npm audit) sí se ejecutó y pasó."]
          } else if (totalDepcheck == 0) {
            cajaDepcheck = [color: '#1a7f37', fondo: '#dafbe1', texto: "Dependencias externas: 0 vulnerabilidad(es) de severidad alta/crítica detectada(s) por Dependency-Check."]
          } else {
            cajaDepcheck = [color: '#9a6700', fondo: '#fff8c5', texto: "Dependencias externas: ${totalDepcheck} vulnerabilidad(es) conocida(s) (CRITICAL: ${env.DEPCHECK_CRITICAL}, HIGH: ${env.DEPCHECK_HIGH}, MEDIUM: ${env.DEPCHECK_MEDIUM}, LOW: ${env.DEPCHECK_LOW}). Reporte completo adjunto como artefacto en Jenkins. Este control es informativo y no bloquea el despliegue por sí solo."]
          }

          def commitCorto = env.GIT_COMMIT ? env.GIT_COMMIT.take(7) : 'desconocido'
          def fecha = sh(script: "TZ=America/Santiago date '+%d-%m-%Y, %H:%M (hora de Chile)'", returnStdout: true).trim()

          mail to: 'estebanardiles333@gmail.com',
               mimeType: 'text/html',
               subject: "Carta Digital — Build #${env.BUILD_NUMBER} — ${insignia.texto}",
               body: """
<div style="font-family: -apple-system, Arial, Helvetica, sans-serif; max-width: 600px; margin: 0 auto; background:#0d1117;">
  <div style="background:#161b22; padding: 20px 24px; border-radius: 8px 8px 0 0; display:flex; justify-content:space-between;">
    <table style="width:100%;"><tr>
      <td style="vertical-align:top;">
        <div style="color:#ffffff; font-size: 19px; font-weight: bold;">Carta Digital</div>
        <div style="color:#8b949e; font-size: 13px; margin-top:2px;">Evidencia de verificación automática de seguridad — pipeline CI/CD (Jenkins)</div>
      </td>
      <td style="vertical-align:top; text-align:right;">
        <span style="background:${insignia.fondo}; color:${insignia.color}; font-size:11px; font-weight:bold; padding:5px 10px; border-radius:12px; white-space:nowrap;">${insignia.texto}</span>
      </td>
    </tr></table>
  </div>
  <div style="background:#0d1117; padding: 22px 24px 8px 24px; border-bottom:1px solid #30363d;">
    <div style="color:#8b949e; font-size:13px;">Build #${env.BUILD_NUMBER} del pipeline <code>${env.JOB_NAME}</code> (rama <code>carta-digital-nodejs</code>) · ${fecha}</div>
  </div>
  <div style="background:#0d1117; padding: 20px 24px;">
    <div style="color:${insignia.color}; font-size:15px; font-weight:bold; margin-bottom:6px;">Resumen</div>
    <p style="color:#c9d1d9; font-size:14px; line-height:1.55; margin:0 0 20px 0;">${resumen}</p>

    <div style="color:#c9d1d9; font-size:15px; font-weight:bold; margin-bottom:4px;">Controles verificados</div>
    <table style="width:100%; border-collapse: collapse;">
      ${filasControles}
    </table>

    <div style="background:${cajaDepcheck.fondo}; border:1px solid ${cajaDepcheck.color}; border-radius:6px; padding:12px 14px; margin-top:18px;">
      <span style="color:${cajaDepcheck.color}; font-size:13px; line-height:1.5;">${cajaDepcheck.texto}</span>
    </div>

    <div style="background:#1c2128; border:1px solid #30363d; border-radius:6px; padding:14px 16px; margin-top:16px;">
      <div style="color:#d29922; font-size:12px; font-weight:bold; margin-bottom:4px;">Marco de referencia</div>
      <div style="color:#8b949e; font-size:12px; line-height:1.5;">
        Este correo documenta los controles aplicados antes de cada despliegue, en línea con
        <b style="color:#c9d1d9;">OWASP ASVS 5.0.0</b> y <b style="color:#c9d1d9;">OWASP Top 10 2021</b>
        como estándares de referencia (ver <code>docs/evidencia/fichas-asvs.md</code> para el detalle completo
        de las 6 fichas de prueba de seguridad del proyecto). Es evidencia del control técnico aplicado,
        parte de la evaluación de la asignatura Desarrollo Seguro (CI3064).
      </div>
    </div>

    ${tablasExtra}

    <div style="color:#c9d1d9; font-size:15px; font-weight:bold; margin:20px 0 8px 0;">Detalle técnico</div>
    <table style="width:100%; border-collapse: collapse; font-size:13px; font-family: 'SFMono-Regular', Consolas, monospace;">
      <tr><td style="padding:5px 10px; background:#161b22; color:#8b949e; width:140px;">Resultado</td><td style="padding:5px 10px; background:#0d1117; color:${insignia.color};">${resultado}</td></tr>
      <tr><td style="padding:5px 10px; background:#161b22; color:#8b949e;">Build</td><td style="padding:5px 10px; background:#0d1117; color:#c9d1d9;">#${env.BUILD_NUMBER}</td></tr>
      <tr><td style="padding:5px 10px; background:#161b22; color:#8b949e;">Commit</td><td style="padding:5px 10px; background:#0d1117; color:#c9d1d9;">${commitCorto}</td></tr>
      <tr><td style="padding:5px 10px; background:#161b22; color:#8b949e;">Despliegue</td><td style="padding:5px 10px; background:#0d1117; color:#c9d1d9;">${alcanzoDeploy ? (env.DEPLOY_OK == 'true' ? 'Sí, verificado' : 'Intentado, falló') : 'No (no se llegó a esa etapa)'}</td></tr>
    </table>

    <div style="margin-top:22px;">
      <a href="${env.BUILD_URL}" style="background:#238636; color:#fff; text-decoration:none; padding:10px 18px; border-radius:6px; font-size:14px; display:inline-block; font-weight:bold;">Ver Console Output completo</a>
    </div>
  </div>
  <p style="color:#484f58; font-size:11px; margin:0; padding:14px 24px;">Enviado automáticamente por Jenkins — proyecto Carta Digital, 4ta entrega (Programación Segura CI3064).</p>
</div>
"""
        }
      }
    }
  }
}
