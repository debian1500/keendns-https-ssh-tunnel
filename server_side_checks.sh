#!/usr/bin/env bash

# Добавить:
# Подключение к серверу через алиас в ssh, а не только ip+ключ - в процессе

# Проверка работы сервера ssh - ping + ssh-настройки (не пускает с ключом и т.п.)


# Работа домена - 404 (не настроен\роутер или сервер выключены), 424 (надо обновить прошивку), возможно 403


# Добавить предупреждение про отключение входа по паролю на сервере для безопасности и вход только по ключам

# Добавить проверку наличия бинарника wstunnel, если нету - просить указать путь либо согласиться с установкой


#=== 1. Проверка введённых аргументов 
usage() {
# "Сырой" вывод через EOF
    echo "
server_side.sh - usage:
    ./server_side.sh [type=ip-key/alias] [user@server_ip/alias_name] [server_key] [domain]
    type=ip-key - IP и ключ сервера (два аргумента)
    type=alias - брать по алиасу из .ssh/config
    user@server_ip - имя пользователя и IP сервера по стандарту ssh
    alias_name - имя алиаса из конфига
    server_key - SSH-ключ для сервера (не вводится при type=alias)
    domain - ваш домен KeenDNS (важно: уже должен быть настроен на момент запуска)
"
}

#======
# Можно попрбоовать потом заменить на if [[ $# -ne 3 ]], если ключ будем требовать обязательно

# 1. Проверка нарушения количества аргументов - должно быть не ноль и не больше 4х
if [[ $# -eq 0 || $# -gt 4 ]]; then
  # -eq = equal; -ge = greater than
    usage
    exit 2 # Misuse

# 2. Проверка - вызов справки
elif [[ "$1" == "--help" || "$1" == "-h" ]]; then
    usage
    exit 0 # Нормальное завершение
fi

if [[ $1 == "type=ip-key" ]]; then
  export SSH_IP="$2"
  export SSH_KEY="$3"
  export KEENDNS_DOMAIN="$4"
  SSH_CMD () {
    ssh "$SSH_IP" -i "$SSH_KEY" "$@"
  }
  
  SSH_TTY () {
    ssh "$SSH_IP" -i "$SSH_KEY" -t "$@"
  }

  
elif [[ $1 == "type=alias" ]]; then
  export SSH_ALIAS="$2"
  # Ключ не вводится, так как считаем, что в алиасе он обычно уже есть
  export KEENDNS_DOMAIN="$3"
  SSH_CMD () {
    ssh "$SSH_ALIAS" "$@"
  }

  SSH_TTY () {
    ssh "$SSH_ALIAS" -t "$@"  
  }
fi
  # add parse ~/.ssh/config
  # PSEUDOCODE:
  # open ~/.ssh/config
  # find "$SSH_ALIAS" in ~/.ssh/config
  # if not find: echo "Такого алиаса нет"; exit 1

# debug
echo "$SSH_IP $SSH_KEY $KEENDNS_DOMAIN"

# Проверяем соединение
if SSH_CMD -o BatchMode=yes -o ConnectTimeout=5 true &>/dev/null
then
  echo "Exit code: $?. OK"
  # continue
else  
  echo "Exit code: $?. FAIL"
  exit 1
fi
  
