#!/usr/bin/env node
/**
 * Ayudante del Jenkinsfile: convierte reportes de CI en lineas simples
 * "a|b|c" que el pipeline arma como tablas en el correo y en el registro
 * del build.
 *
 *   node scripts/resumen-ci.js junit test-results/junit.xml
 *     -> una linea por suite:  nombre|pruebas|fallidas|omitidas|segundos
 *   node scripts/resumen-ci.js audit audit.json
 *     -> una linea:            criticas|altas|moderadas|bajas
 *
 * Si el archivo no existe o no se puede leer, no imprime nada (el pipeline
 * lo trata como "sin datos"; nunca debe romper el build por esto).
 */
const fs = require("fs");

const [modo, archivo] = process.argv.slice(2);

function leer() {
  try {
    return fs.readFileSync(archivo, "utf8");
  } catch {
    return null;
  }
}

function atributo(etiqueta, nombre) {
  const m = etiqueta.match(new RegExp("\\b" + nombre + '="([^"]*)"'));
  return m ? m[1] : "";
}

function desescapar(texto) {
  return texto
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&amp;/g, "&");
}

const contenido = leer();
if (contenido === null) process.exit(0);

if (modo === "junit") {
  const etiquetas = contenido.match(/<testsuite\s[^>]*>/g) || [];
  for (const t of etiquetas) {
    const nombre = desescapar(atributo(t, "name")).replace(/\|/g, "/");
    console.log(
      [nombre, atributo(t, "tests") || "0", atributo(t, "failures") || "0", atributo(t, "skipped") || "0", atributo(t, "time") || "0"].join("|")
    );
  }
} else if (modo === "audit") {
  try {
    const v = JSON.parse(contenido).metadata.vulnerabilities;
    console.log([v.critical || 0, v.high || 0, v.moderate || 0, v.low || 0].join("|"));
  } catch {
    /* sin datos */
  }
}
