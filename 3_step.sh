#!/bin/bash
set -e

DATA_DIR="/var/lib/postgresql/limited_space/database"
PG_BIN="/usr/lib/postgresql/14/bin"
PG_PORT=5433

echo "=== Step 3: Восстановление основного узла как standby ==="

echo "1. Останавливаем PostgreSQL на старом master..."
su - postgres -c "export PATH=$PG_BIN:\$PATH && pg_ctl -D $DATA_DIR stop -m fast || echo 'Сервер не запущен'"

echo "2. Очищаем директорию данных..."
su - postgres -c "rm -rf $DATA_DIR/*"

echo "3. Создаём новую реплику с текущего primary (standby)..."
su - postgres -c "
  export PATH=$PG_BIN:\$PATH
  PGPASSWORD=123 pg_basebackup -h postgres-standby -p $PG_PORT -U replicator \
    -D $DATA_DIR -P -v -R --wal-method=stream \
    -C -S replica_slot_restored
"

echo "4. Проверяем наличие standby.signal..."
su - postgres -c "test -f $DATA_DIR/standby.signal && echo 'Standby mode configured'"

echo "5. Запускаем PostgreSQL в режиме standby..."
su - postgres -c "
  export PATH=$PG_BIN:\$PATH
  pg_ctl -D $DATA_DIR start
"