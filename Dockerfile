ARG CORE_REV=7d1d3b1a04468000fb38454bdf042a5cc9361778
FROM node:22-bookworm-slim AS ui
WORKDIR /ui
RUN npm install --no-audit --no-fund react@19.1.1 react-dom@19.1.1 esbuild@0.25.9
COPY app.jsx .
RUN ./node_modules/.bin/esbuild app.jsx --bundle --minify --outfile=app.js

FROM rust:1-bookworm AS build
WORKDIR /src
ARG CORE_REV
RUN git init upstream && cd upstream && git fetch --depth=1 https://github.com/igorsyrbu/openboard.git "$CORE_REV" && git checkout --detach FETCH_HEAD && test "$(git rev-parse HEAD)" = "$CORE_REV"
COPY Cargo.toml .
COPY main.rs .
RUN cargo test --release --bin board && cargo build --release

FROM node:24-bookworm-slim
LABEL org.opencontainers.image.version="0.3.0" org.opencontainers.image.source="https://github.com/Kilowatt-W/openboard-api"
RUN apt-get update && apt-get install -y --no-install-recommends curl git && rm -rf /var/lib/apt/lists/* && mkdir /data && chown 10001:10001 /data
WORKDIR /app
COPY --from=build /src/target/release/board /app/board
COPY --from=build /src/upstream/LICENSE /app/LICENSE.openboard
COPY --from=ui /ui/app.js static/app.js
ARG CORE_REV
ENV OPENBOARD_REV=$CORE_REV OPENBOARD_RELEASE=v0.3.0
COPY sync.mjs gateway.mjs auth.test.mjs mcp.mjs upstream.mjs ./
RUN node --test auth.test.mjs
COPY index.html style.css static/
USER 10001:10001
EXPOSE 8080
CMD ["node","gateway.mjs"]
