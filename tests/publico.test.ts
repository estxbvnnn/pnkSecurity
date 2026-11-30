import request from "supertest";
import { createApp } from "../src/app";
import { pool } from "../src/config/db";
import { env } from "../src/config/env";

const app = createApp();

describe("API pública (carta)", () => {
  afterAll(async () => {
    await pool.end();
  });

  it("GET /api/restaurantes lista los restaurantes activos", async () => {
    const res = await request(app).get("/api/restaurantes");
    expect(res.status).toBe(200);
    expect(res.body.restaurantes.map((r: { nombre: string }) => r.nombre)).toContain("Afríca Restobar");
  });

  it("GET /api/restaurantes/:slug muestra la carta de un restaurante válido", async () => {
    const res = await request(app).get("/api/restaurantes/africarestobar");
    expect(res.status).toBe(200);
    const nombres = res.body.secciones.flatMap((s: { categoriasConItems: { items: { nombre: string }[] }[] }) =>
      s.categoriasConItems.flatMap((c) => c.items.map((i) => i.nombre))
    );
    expect(nombres).toContain("Ensalada Cesar");
  });

  it("GET /api/restaurantes/:slug con slug inexistente devuelve 404", async () => {
    const res = await request(app).get("/api/restaurantes/noexiste");
    expect(res.status).toBe(404);
    expect(res.body.ok).toBe(false);
  });

  it("GET /health responde ok e informa la versión desplegada (usado por el healthcheck de Docker/balanceador)", async () => {
    const res = await request(app).get("/health");
    expect(res.status).toBe(200);
    expect(res.body.ok).toBe(true);
    expect(typeof res.body.version).toBe("string");
  });

  // ASVS 16.5.1 — manejo de errores: un fallo de acceso a datos debe
  // terminar en una respuesta genérica, sin divulgar la traza, el mensaje
  // real del motor de base de datos ni credenciales (ver src/middlewares/errorHandler.ts).
  it("un fallo de acceso a datos devuelve un error genérico, sin divulgar detalles internos", async () => {
    const detalleSensible =
      'connection to server at "db-interna.red-privada.local" (10.0.5.17), port 5432 failed: FATAL: password authentication failed for user "carta_app"';
    // pool.query tiene muchos overloads (segun los tipos de pg); el cast
    // "as never" evita que TS intente unificarlos todos al inferir el tipo
    // del mock -- patron habitual para espiar metodos sobrecargados.
    const queryEspiada = jest.spyOn(pool, "query").mockRejectedValueOnce(new Error(detalleSensible) as never);
    const eraProd = env.isProd;
    // El entorno de tests corre con NODE_ENV=test (ver tests/env.setup.ts),
    // así que env.isProd es false por defecto; se fuerza a true acá para
    // probar el comportamiento real de producción del error handler.
    (env as { isProd: boolean }).isProd = true;

    try {
      const res = await request(app).get("/api/restaurantes");
      expect(res.status).toBe(500);
      expect(res.body.ok).toBe(false);
      expect(res.body.error).toBe("Error interno del servidor.");
      // Ni el host/IP de la base, ni el usuario, ni "FATAL"/"password" del
      // error real de Postgres deben llegar nunca al cliente.
      const cuerpoCrudo = JSON.stringify(res.body);
      expect(cuerpoCrudo).not.toContain("10.0.5.17");
      expect(cuerpoCrudo).not.toContain("carta_app");
      expect(cuerpoCrudo).not.toContain("password");
      expect(cuerpoCrudo).not.toContain("FATAL");
    } finally {
      (env as { isProd: boolean }).isProd = eraProd;
      queryEspiada.mockRestore();
    }

    // Prueba de regresión: con la base "recuperada" (el mock solo afectaba
    // una llamada), la misma ruta vuelve a responder con éxito normal.
    const res2 = await request(app).get("/api/restaurantes");
    expect(res2.status).toBe(200);
  });
});
