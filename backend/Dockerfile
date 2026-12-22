FROM rust:1-bookworm AS builder

WORKDIR /app

# Copiamos primero manifiestos y fuentes del workspace para compilar el binario release
COPY Cargo.toml Cargo.lock ./
COPY backend ./backend

RUN cargo build --release --package backend

FROM debian:bookworm-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY --from=builder /app/target/release/backend /usr/local/bin/backend

EXPOSE 8080

CMD ["backend"]
