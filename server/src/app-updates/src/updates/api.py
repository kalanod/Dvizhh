from functools import lru_cache

from fastapi import FastAPI, HTTPException, Response
from fastapi.responses import StreamingResponse
from minio.error import S3Error
from urllib3.exceptions import HTTPError

from .release import BUCKET, Build, apk, current, storage

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
reader = lru_cache(maxsize=1)(storage)


@app.get("/health")
def health():
    return {"ok": True}


@app.get("/updates/v1/check")
def check(response: Response):
    try:
        release = current(reader())
    except (S3Error, HTTPError, ValueError, OSError) as exc:
        raise HTTPException(503, "Release metadata unavailable") from exc
    headers = {"Cache-Control": "no-store"}
    if release is None:
        return Response(status_code=204, headers=headers)
    response.headers.update(headers)
    return {
        **release.model_dump(),
        "download_url": f"/updates/{apk(release.latest_build)}",
    }


@app.get("/updates/android/{build}.apk")
def download(build: Build):
    try:
        stream = reader().get_object(BUCKET, apk(build))
    except S3Error as exc:
        status = 404 if exc.code == "NoSuchKey" else 503
        raise HTTPException(status, "APK unavailable") from exc
    except (HTTPError, OSError) as exc:
        raise HTTPException(503, "Storage unavailable") from exc

    def chunks():
        try:
            yield from stream.stream(256 * 1024)
        finally:
            stream.close()
            stream.release_conn()

    return StreamingResponse(
        chunks(),
        media_type="application/vnd.android.package-archive",
        headers={
            "Content-Length": stream.headers["Content-Length"],
            "Content-Disposition": f'attachment; filename="dvizzh-{build}.apk"',
            "X-Content-Type-Options": "nosniff",
        },
    )
