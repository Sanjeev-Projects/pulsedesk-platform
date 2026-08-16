# # ---------- Stage 1: Build ----------
# FROM node:22-alpine AS build

# WORKDIR /app

# # Install dependencies
# COPY package*.json ./
# RUN npm ci

# # Copy source code
# COPY . .

# # Build the application
# RUN npm run build

# # ---------- Stage 2: Production ----------
# FROM node:22-alpine AS runtime

# WORKDIR /app


# # Copy package files
# COPY package*.json ./



# # Copy the built application from the build stage
# COPY --from=build /app ./

# EXPOSE 8080

# CMD ["npm","run", "dev", "--", "--host", "0.0.0.0"]



# Multi-stage Dockerfile: build React app with Vite, serve with nginx

FROM node:18-alpine AS build
WORKDIR /app
COPY package*.json ./
RUN npm ci --silent
COPY . .
RUN npm run build

FROM nginx:stable-alpine
# Copy built assets
COPY --from=build /app/dist /usr/share/nginx/html
# Use a template that will be rendered at container start with envsubst
COPY default.conf.template /etc/nginx/conf.d/default.conf.template
# Ensure a simple health file exists for readiness probes
RUN mkdir -p /usr/share/nginx/html && echo -n "ok" > /usr/share/nginx/html/nginx-health
EXPOSE 80
# Render template at startup and start nginx
CMD ["/bin/sh", "-c", "envsubst '$BACKEND_HOST $BACKEND_PORT' < /etc/nginx/conf.d/default.conf.template > /etc/nginx/conf.d/default.conf && nginx -g 'daemon off;'"]
