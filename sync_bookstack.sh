#!/bin/bash
set -e

# === Source Configuration (Old Server 10.0.0.3) ===
SRC_HOST="root@10.0.0.3"
SRC_DIR="/var/www/html/bookstack"
SRC_DB_USER="bookstackuser"
SRC_DB_PASS="bookstackpass"
SRC_DB_NAME="bookstackdb"
OLD_URL="https://note.homesitetw.com/"

# === Destination Configuration (New Docker Host) ===
DEST_DIR="/var/lib/docker/volumes/bookstack"
BK_CONTAINER="bookstack"
DB_CONTAINER="mariadb"
DEST_DB_HOST="192.168.0.245:3306"
DEST_DB_USER="bookstackuser"
DEST_DB_PASS="bookstackpass"
DEST_DB_NAME="bookstackdb"
NEW_URL="http://192.168.0.245:9005/"

# Auto-detect destination folder UID/GID (e.g. 911:911 or 1000:1000)
TARGET_UID=$(stat -c '%u' "$DEST_DIR/www")
TARGET_GID=$(stat -c '%g' "$DEST_DIR/www")

echo "[1/5] Stopping BookStack container..."
docker stop "$BK_CONTAINER"

echo "[2/5] Syncing files via rsync (UID:GID = $TARGET_UID:$TARGET_GID)..."
mkdir -p "$DEST_DIR/log/bookstack" "$DEST_DIR/backups" "$DEST_DIR/www/files" "$DEST_DIR/www/images" "$DEST_DIR/www/themes" "$DEST_DIR/www/uploads"

# Optional: Uncomment the block below on first migration to sync .env and patch new DB/URL settings
# rsync -avz --chown="$TARGET_UID:$TARGET_GID" "$SRC_HOST:$SRC_DIR/.env" "$DEST_DIR/www/.env"
# sed -i "s|^APP_URL=.*|APP_URL=$NEW_URL|" "$DEST_DIR/www/.env"
# sed -i "s|^DB_HOST=.*|DB_HOST=$DEST_DB_HOST|" "$DEST_DIR/www/.env"
# sed -i "s|^DB_DATABASE=.*|DB_DATABASE=$DEST_DB_NAME|" "$DEST_DIR/www/.env"
# sed -i "s|^DB_USERNAME=.*|DB_USERNAME=$DEST_DB_USER|" "$DEST_DIR/www/.env"
# sed -i "s|^DB_PASSWORD=.*|DB_PASSWORD=$DEST_DB_PASS|" "$DEST_DIR/www/.env"
# chown "$TARGET_UID:$TARGET_GID" "$DEST_DIR/www/.env"

rsync -avz --chown="$TARGET_UID:$TARGET_GID" "$SRC_HOST:$SRC_DIR/storage/logs/laravel.log" "$DEST_DIR/log/bookstack/laravel.log"
rsync -avz --delete --chown="$TARGET_UID:$TARGET_GID" "$SRC_HOST:$SRC_DIR/storage/backups/" "$DEST_DIR/backups/"
rsync -avz --delete --chown="$TARGET_UID:$TARGET_GID" "$SRC_HOST:$SRC_DIR/storage/uploads/files/" "$DEST_DIR/www/files/"
rsync -avz --delete --chown="$TARGET_UID:$TARGET_GID" "$SRC_HOST:$SRC_DIR/storage/uploads/images/" "$DEST_DIR/www/images/"
rsync -avz --delete --chown="$TARGET_UID:$TARGET_GID" "$SRC_HOST:$SRC_DIR/themes/" "$DEST_DIR/www/themes/"
rsync -avz --delete --chown="$TARGET_UID:$TARGET_GID" "$SRC_HOST:$SRC_DIR/public/uploads/" "$DEST_DIR/www/uploads/"

echo "[3/5] Dropping existing tables in $DEST_DB_NAME and importing from $SRC_DB_NAME..."
DROP_TABLES=$(docker exec -i "$DB_CONTAINER" mariadb -N -s -u "$DEST_DB_USER" -p"$DEST_DB_PASS" -e \
  "SELECT CONCAT('DROP TABLE IF EXISTS \`', table_name, '\`;') FROM information_schema.tables WHERE table_schema = '$DEST_DB_NAME';")

if [ -n "$DROP_TABLES" ]; then
  docker exec -i "$DB_CONTAINER" mariadb -u "$DEST_DB_USER" -p"$DEST_DB_PASS" "$DEST_DB_NAME" -e \
    "SET FOREIGN_KEY_CHECKS = 0; $DROP_TABLES SET FOREIGN_KEY_CHECKS = 1;"
fi

# Dump from SRC_DB and pipe directly into DEST_DB (mysqldump does not hardcode DB name unless --databases is used)
ssh "$SRC_HOST" "mysqldump --single-transaction -u $SRC_DB_USER -p$SRC_DB_PASS $SRC_DB_NAME" | \
  docker exec -i "$DB_CONTAINER" mariadb -u "$DEST_DB_USER" -p"$DEST_DB_PASS" "$DEST_DB_NAME"

echo "[4/5] Starting BookStack container..."
docker start "$BK_CONTAINER"
sleep 5

echo "[5/5] Updating URL ($OLD_URL -> $NEW_URL) and clearing cache..."
docker exec -i "$BK_CONTAINER" php /app/www/artisan bookstack:update-url --force "$OLD_URL" "$NEW_URL"
docker exec -i "$BK_CONTAINER" php /app/www/artisan cache:clear
docker exec -i "$BK_CONTAINER" php /app/www/artisan view:clear

echo "All steps completed! BookStack is synced and running at $NEW_URL"