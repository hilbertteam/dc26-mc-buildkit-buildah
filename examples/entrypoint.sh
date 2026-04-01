#!/bin/sh
# Simple entrypoint script for demo container

set -e

echo "==================================="
echo "Container started successfully!"
echo "==================================="
echo ""
echo "Build info:"
echo "  - Image built with: ${BUILD_TOOL:-unknown}"
echo "  - Commit SHA: ${CI_COMMIT_SHA:-unknown}"
echo "  - Branch: ${CI_COMMIT_REF_NAME:-unknown}"
echo ""
echo "Environment:"
echo "  - User: $(whoami)"
echo "  - UID: $(id -u)"
echo "  - Working dir: $(pwd)"
echo ""

# Simple HTTP server for healthcheck
echo "Starting HTTP server on port 8080..."

# Create a simple response
mkdir -p /tmp/www
cat > /tmp/www/index.html << 'EOF'
<!DOCTYPE html>
<html>
<head><title>Demo App</title></head>
<body>
<h1>Hello from Buildah/BuildKit Demo!</h1>
<p>This container was built without Docker-in-Docker.</p>
</body>
</html>
EOF

cat > /tmp/www/health << 'EOF'
{"status": "healthy"}
EOF

# Use busybox httpd or python
if command -v python3 > /dev/null 2>&1; then
    cd /tmp/www && python3 -m http.server 8080
elif command -v busybox > /dev/null 2>&1; then
    busybox httpd -f -p 8080 -h /tmp/www
else
    echo "No HTTP server available, sleeping..."
    exec sleep infinity
fi
