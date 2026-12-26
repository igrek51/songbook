#!/bin/bash
set -e

echo "Migrating database..."

python crude/djangoapp/manage.py migrate --no-input

echo "Migration completed."
