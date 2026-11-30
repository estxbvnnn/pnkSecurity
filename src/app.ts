import express, { Express } from "express";
import path from "path";
import { sessionMiddleware } from "./middlewares/session";
import { securityHeaders } from "./middlewares/security";
import { csrfToken } from "./middlewares/csrf";
import { errorHandler, notFoundHandler } from "./middlewares/errorHandler";
import { router } from "./routes";
import { adminRouter } from "./routes/admin";

export function createApp(): Express {
  const app = express();

  app.disable("x-powered-by"); // no filtrar la tecnología/versión del servidor

  app.set("view engine", "ejs");
  app.set("views", path.join(__dirname, "views"));

  app.use(securityHeaders);
  app.use(express.urlencoded({ extended: false }));
  app.use(express.json());
  app.use(sessionMiddleware);
  app.use(csrfToken);

  app.use(express.static(path.join(__dirname, "public")));
  // Assets de la SPA de React (JS/CSS con hash, ver frontend/vite.config.ts).
  app.use(express.static(path.join(__dirname, "public-spa")));

  // Usado por Docker/Jenkins/el balanceador para verificar que la app está
  // viva. "version" la fija scripts/deploy.sh (APP_VERSION) al desplegar --
  // permite demostrar que version llego a cada instancia sin tener que
  // entrar por SSH a revisarla.
  app.get("/health", (_req, res) =>
    res.status(200).json({ ok: true, version: process.env.APP_VERSION ?? "desconocida" })
  );

  app.use("/admin", adminRouter);
  app.use("/api", router);

  // Fallback de la SPA: cualquier otra ruta GET (/, /africarestobar, /carrito,
  // etc.) sirve el index.html de React, que resuelve la ruta en el cliente
  // (react-router) y pide los datos a /api/*.
  app.get("*", (_req, res) => {
    res.sendFile(path.join(__dirname, "public-spa", "index.html"));
  });

  app.use(notFoundHandler);
  app.use(errorHandler);

  return app;
}
