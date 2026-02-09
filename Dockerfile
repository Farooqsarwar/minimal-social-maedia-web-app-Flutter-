# Stage 1: Use Nginx to serve the app
FROM nginx:alpine

# Copy the "build/web" folder from your LOCAL machine into the container
# This assumes you have already run 'flutter build web' locally
COPY build/web /usr/share/nginx/html

# Expose port 80
EXPOSE 80

# Start Nginx server
CMD ["nginx", "-g", "daemon off;"]