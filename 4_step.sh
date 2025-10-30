#!/bin/bash
set -e

MASTER_NAME="postgres-master"
STANDBY_NAME="postgres-standby"
MASTER_DATA_DIR="/var/lib/postgresql/limited_space/database"
STANDBY_DATA_DIR="/var/lib/postgresql/database"
PG_PORT=5433
PG_BIN="/usr/lib/postgresql/14/bin"
REPL_USER="replicator"
REPL_PASS="123"
REPL_SLOT="replica_slot_back"

PCP_USER="pgpool"
PCP_PASS="123456"
PCP_PORT=9898

echo "=== Step 4: Безопасная ротация ролей в pgpool ==="

echo "0. Настроим .pcp{conf,pass}"
docker exec pgpool-client bash -c "echo 'pgpool:$(pg_md5 $PCP_PASS)' > /etc/pgpool2/pcp.conf"
docker exec pgpool-client bash -c "echo 'localhost:$PCP_PORT:$PCP_USER:$PCP_PASS' > ~/.pcppass && chmod 600 ~/.pcppass"

echo "1. DETACH старый standby (node 1) — все SELECT уедут на любого UP-узла"
docker exec pgpool-client pcp_detach_node -U $PCP_USER -h localhost -p $PCP_PORT -n 1 -w

echo "2. PROMOTE postgres-master (node 0)"
docker exec -u postgres $MASTER_NAME bash -c "
  export PATH=$PG_BIN:\$PATH
  pg_ctl -D $MASTER_DATA_DIR promote
"

echo "3. ATTACH node 0 обратно как master"
docker exec pgpool-client pcp_attach_node -U $PCP_USER -h localhost -p $PCP_PORT -n 0 -w

echo "4. Останавливаем и очищаем старый standby ($STANDBY_NAME)"
docker exec -u postgres $STANDBY_NAME bash -c "
  export PATH=$PG_BIN:\$PATH
  pg_ctl -D $STANDBY_DATA_DIR stop -m fast || echo 'Already stopped'
  rm -rf $STANDBY_DATA_DIR/*
"

echo "5. Создаём новую реплику из freshly promoted master"
docker exec -u postgres $STANDBY_NAME bash -c "
  export PATH=$PG_BIN:\$PATH
  PGPASSWORD=$REPL_PASS pg_basebackup -h $MASTER_NAME -p $PG_PORT -U $REPL_USER \
    -D $STANDBY_DATA_DIR -P -v -R --wal-method=stream \
    -C -S $REPL_SLOT
"

echo "6. Запускаем новый standby"
docker exec -u postgres $STANDBY_NAME bash -c "
  export PATH=$PG_BIN:\$PATH
  pg_ctl -D $STANDBY_DATA_DIR start
"

echo "7. Убеждаемся, что standby подключился"
docker exec $MASTER_NAME psql -U postgres -p $PG_PORT -c "
  SELECT application_name, state, sync_state
    FROM pg_stat_replication
   WHERE application_name = '$REPL_SLOT';
"

echo "8. Перезагружаем pgpool с актуальным конфигом"
docker exec pgpool-client bash -c "
  pkill pgpool
  pgpool -f /etc/pgpool2/pgpool.conf
"

echo "9. ATTACH новый standby (node 1)"
docker exec pgpool-client pcp_attach_node -U $PCP_USER -h localhost -p $PCP_PORT -n 1 -w

echo "=== Done: master = node 0, standby = node 1, SELECT без прерываний ==="
