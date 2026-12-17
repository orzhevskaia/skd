FROM python:3.11-slim
COPY requirements.txt /tmp/
RUN pip install --no-cache-dir --timeout 180 -r /tmp/requirements.txt
RUN apt-get update && apt-get install -y --no-install-recommends libgl1 libegl1 libxkbcommon0 libdbus-1-3 libfontconfig1 fonts-dejavu-core libglib2.0-0 && rm -rf /var/lib/apt/lists/*
WORKDIR /work
ENV QT_QPA_PLATFORM=offscreen PYTHONDONTWRITEBYTECODE=1
