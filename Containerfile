FROM golang:1.23-bookworm

RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    binutils \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /lab

COPY . /lab

CMD ["make", "all"]
