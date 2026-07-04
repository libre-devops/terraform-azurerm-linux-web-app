"""A FastAPI hello world on App Service Linux.

Run by the app_command_line set in the example (uvicorn binding the platform port). Logs go
through the stdlib logging module: they stream live (Log stream) and land in Application
Insights as traces when the connection string is wired, so this app logs every request.
"""

import logging
import time

from fastapi import FastAPI, Request

logger = logging.getLogger("app")

app = FastAPI(title="Libre DevOps hello world")


@app.middleware("http")
async def log_requests(request: Request, call_next):
    started = time.perf_counter()
    response = await call_next(request)
    elapsed_ms = (time.perf_counter() - started) * 1000
    logger.info("%s %s responded %s in %.1fms", request.method, request.url.path, response.status_code, elapsed_ms)
    return response


@app.get("/api/hello")
async def hello():
    logger.info("hello endpoint invoked")
    return {"message": "Hello from FastAPI on App Service Linux"}


@app.get("/api/health")
async def health():
    return {"status": "ok"}
