from component import definitions, find

from io import BytesIO
from pathlib import Path, PurePosixPath
from types import SimpleNamespace as NS
from unittest.mock import AsyncMock


def load(root, platform):
    ns = definitions(
        find(root, "upload_files.py"),
        {"create_file_upload"},
        dict(
            MultiPartParser=NS(),
            BytesIO=BytesIO,
            Path=Path,
            PurePosixPath=PurePosixPath,
            SmallFileUpload=lambda *args: args,
        ),
    )

    def upload(name, data):
        return NS(
            filename=name,
            content_type="text/plain",
            read=AsyncMock(side_effect=[data, b""]),
            close=AsyncMock(),
        )

    return dict(create_file_upload=ns["create_file_upload"], upload=upload)
