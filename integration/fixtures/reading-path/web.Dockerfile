# The production bundle of the web client in the directories that the role `web_client` creates on the
# host. The base images are those of compose/web-operational.yaml. The profile mounts the site file.
FROM node:26-bookworm-slim@sha256:91800df00693b328158b9ed5ed77eb28d63afdba500fed37789eed57dc17e214 AS builder
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --legacy-peer-deps
COPY . .
RUN npm run build

FROM nginx:1.30-alpine@sha256:83cc137be6094da4a311e2882a048eb15d463ff06250f4c05dd611d27468bdce
COPY --from=builder /app/dist /usr/local/share/ratatoskr-web/releases/run
RUN ln -s releases/run /usr/local/share/ratatoskr-web/current
COPY --from=builder /app/deploy/nginx/security-headers.conf /etc/nginx/snippets/ratatoskr-web-security-headers.conf
