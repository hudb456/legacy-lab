FROM node:22-alpine
WORKDIR /app
COPY package.json ./
RUN npm install --omit=dev --no-audit --no-fund
COPY lab.mjs ./
COPY validate-fabrix-stock.mjs ./
CMD ["node", "lab.mjs"]
