#!/bin/bash

DATA_DIR="/var/lib/postgresql/limited_space/database"
PG_CTL="/usr/lib/postgresql/14/bin/pg_ctl"

echo "Останавливаем PostgreSQL"
su - postgres -c "$PG_CTL -D $DATA_DIR stop"

echo "Эмулируем переполнение диска"
dd if=/dev/zero of=$DATA_DIR/junk1 bs=1M count=30 || true
dd if=/dev/zero of=$DATA_DIR/pg_wal/junk2 bs=1M count=30 || true

echo "Пытаемся запустить PostgreSQL"
su - postgres -c "$PG_CTL -D $DATA_DIR start" || echo "Не удалось запустить PostgreSQL"

echo "Ждём 5 секунд"
sleep 5

echo "Проверка состояния базы данных"
su - postgres -c "psql -p 5433 -d postgres -c '\l'" || echo "Подключение не удалось"

echo "Добавление записи в таблицу orders"
su - postgres -c "psql -p 5433 -d postgres -c \"INSERT INTO orders (customer_name) VALUES ('After failover test');\""

echo "Скрипт завершён"