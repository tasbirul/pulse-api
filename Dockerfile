# syntax=docker/dockerfile:1

# Pinned by version and digest, so every build starts from the same bytes.
ARG NODE_IMAGE=node:26.15.1-alpine3.25@sha256:5f34ae846dc28d3666d2929d94301a3cf79ca946c36f467525ee869dfb171e33

# Stage 1: install production dependencies.
# They are plain JavaScript, so this runs on the build machine's own CPU
# and the result is valid for both amd64 and arm64.
FROM --platform=$BUILDPLATFORM ${NODE_IMAGE} AS deps
WORKDIR /app
COPY app/package.json app/package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

# Stage 2: the image that runs. Only the app and its production dependencies.
FROM ${NODE_IMAGE}
# The app never runs npm, and npm's bundled packages carry their own vulnerabilities.
# busybox has security fixes newer than the base image, so upgrade just those packages.
RUN apk upgrade --no-cache busybox busybox-binsh ssl_client \
    && rm -rf /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx
WORKDIR /app
ENV NODE_ENV=production PORT=8080

COPY --from=deps /app/node_modules ./node_modules
COPY app/package.json ./
COPY app/src ./src

# The "node" user, as a number so Kubernetes can verify it is not root.
# The files stay owned by root, so the app cannot change its own code.
USER 1000:1000
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD ["/bin/sh", "-c", "wget -q -O /dev/null http://127.0.0.1:$PORT/health"]

ARG VERSION=dev
ARG REVISION=unknown
ARG CREATED=unknown
LABEL org.opencontainers.image.title="pulse-api" \
      org.opencontainers.image.description="Small Node.js service for a DevOps assessment" \
      org.opencontainers.image.source="https://github.com/tasbirul/pulse-api" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.created="${CREATED}"

# Run node directly, not "npm start", so SIGTERM reaches the app.
CMD ["node", "src/server.js"]
