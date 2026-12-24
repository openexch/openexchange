# syntax=docker/dockerfile:1
# SPDX-License-Identifier: Apache-2.0
FROM --platform=$BUILDPLATFORM node:22-alpine AS build
ADD https://github.com/openexch/trading-ui.git#4663e399353969207e16ffebf7429ac4645c5adf /src
WORKDIR /src
# Without this the page looks for market data on port 8081, which the demo does
# not publish. nginx.conf serves it on the page's own port.
ENV VITE_MARKET_WS_URL=ws://localhost:3000
RUN npm ci --no-audit --no-fund && npm run build

FROM nginx:1.29-alpine
COPY --from=build /src/dist /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
