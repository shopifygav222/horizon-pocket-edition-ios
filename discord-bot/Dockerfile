FROM node:22-bookworm-slim
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev && mkdir /data && chown node:node /data
COPY core.js bot.js ./
USER node
ENV DB_PATH=/data/memory.sqlite
CMD ["node", "bot.js"]
