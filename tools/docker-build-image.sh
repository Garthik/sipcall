#!/bin/bash
cd "$(dirname "$0")/.."
docker build -t sipcall .
echo "Image 'sipcall' built successfully."
