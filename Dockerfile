FROM rust:1.83-slim AS builder
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY commute-core ./commute-core
COPY commute-server ./commute-server
COPY scriptable ./scriptable
RUN cargo build --release -p commute-server

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends curl ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=builder /app/target/release/commute-server /usr/local/bin/commute-server
ENV PORT=8787
EXPOSE 8787
CMD ["commute-server"]
