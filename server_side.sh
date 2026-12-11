#!/usr/bin/env bash

# =================
# ПРОВЕРКА
#=== 0. Функция проверки введённых аргументов 
usage() {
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


# 1. Проверка аргументов - количество должно быть не ноль и не больше 4х
if [[ $# -eq 0 || $# -gt 4 ]]; then
  # -eq = equal; -ge = greater than
    usage
    exit 2 # Misuse

# 2. Проверка аргументов - вызвана ли справка (help)
elif [[ "$1" == "--help" || "$1" == "-h" ]]; then
    usage
    exit 0 # Нормальное завершение
fi
-
# 3. Проверка типа: ip-key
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

# 3.1. Проверка типа: alias
elif [[ $1 == "type=alias" ]]; then
  
  if [[ $# -ge 4 ]]; then
    usakge
    exit 2
  fi

  export SSH_ALIAS="$2"
  # Ключ не вводится, так как считаем, что в алиасе он обычно уже есть
  export KEENDNS_DOMAIN="$3"
  SSH_CMD () {
    ssh "$SSH_ALIAS" "$@"
  }

  SSH_TTY () {
    ssh "$SSH_ALIAS" -t "$@"  
  }

# 3.1.1 Ищем алиас в конфиге
# Fw - ищет по "концу слова"
  if ! grep -Fw "^Host $SSH_ALIAS" ~/.ssh/config &>/dev/null; then
    echo "Алиас $SSH_ALIAS не найден в ~/.ssh/config."
    exit 1
  fi

else
  usage
  exit 2 # Misuse
fi


# 4. Если прошлые проверки пройдены, проверяем соединение
if SSH_CMD -o BatchMode=yes -o ConnectTimeout=5 true &>/dev/null
 

then
  echo "SSH Connection Test: OK"
  # continue
else  
  echo "SSH Connection Test: Fail (exit code: $?)"
  exit 1
fi

# 5. Если ssh-подключение есть, проверяем настройки ssh-сервера


#if SSH_CMD "grep -Fx 'PasswordAuthentication yes' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf" &>/dev/null; then
#  echo "Внимание: рекомендуется отключить для безопасности авторизацию по паролю на сервере (/etc/ssh/sshd_config - PasswordAuthentication no)"
fi

# 6. Проверяем наличие бинарника (независимо от результата 5 шага)
export WSTUNNEL_EXIST=0
if SSH_CMD 'command -v wstunnel' &>/dev/null; then
  export WSTUNNEL_EXIST=1
  echo "Wstunnel: Already installed on server"
fi


# 7. Проверяем домен KeenDNS
export DOMAIN_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "https://${KEENDNS_DOMAIN}")


if [[ $DOMAIN_CODE == "200" || $DOMAIN_CODE == "302" ]]; then
  echo "Domain curl request: OK ($DOMAIN_CODE)"
elif [[ $DOMAIN_CODE == "424" ]] ; then
  echo "Domain curl request: Error 424. Обновите прошивку роутера Keenetic"
  exit 1

else
  echo "Domain curl request: Error $DOMAIN_CODE"
  exit 1
fi

# ==== РАБОЧАЯ ЧАСТЬ

# Переменная с ссылкой на wstunneltar.gz в зависимости от архитектуры

# 0. Проверяем архитектуру
SERVER_ARCH=$(SSH_CMD 'uname -m')
case $SERVER_ARCH in
  x86_64)  SERVER_ARCH="amd64" ;;
  aarch64) SERVER_ARCH="arm64" ;;
  i386|i686) SERVER_ARCH="386" ;;
  armv6*)  SERVER_ARCH="armv6" ;;
  armv7*)  SERVER_ARCH="armv7" ;;
  *)       echo "Неизвестная архитектура ($SERVER_ARCH). Выход..." && exit 1 ;;
esac


# 1. Качаем бинарник, если тот отсутствует
if [[ $WSTUNNEL_EXIST -eq 0 ]]; then
    echo "wstunnel не найден. Установка на сервере..."
    SSH_CMD "
    mkdir -p '/tmp/wstunnel'
    cd '/tmp/wstunnel'
    wget 'https://github.com/erebe/wstunnel/releases/download/v11.1.0/wstunnel_11.1.0_linux_$SERVER_ARCH.tar.gz'
    tar -xf 'wstunnel_11.1.0_linux_$SERVER_ARCH.tar.gz'
    "
fi
# 2. Создаем службу systemd (перезаписываем)
SSH_CMD 'tee /tmp/wstunnel_ssh.service' << 'EOF' &>/dev/null
[Unit]
Description=WSTunnel SSH tunnel
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
# Запуск от "никого" - чтобы туннель не работал на приём в root
User=nobody
Group=nogroup

ExecStart=/usr/local/bin/wstunnel server ws://127.0.0.1:8080 --restrict-to 127.0.0.1:22

# Автоматический перезапуск при падении через 5 секунд
Restart=always
RestartSec=5

# Защита от бесконечного цикла перезапусков при критической ошибке
StartLimitIntervalSec=60
StartLimitBurst=5

[Install]
WantedBy=multi-user.target
EOF


# 3. Этап с вводом пароля - сразу установка бинарника и запуск службы

if [[ $WSTUNNEL_EXIST -eq 0 ]]; then
  echo "wstunnel не найден. Будет произведена установка и создание службы wstunnel_ssh на сервере."
  SSH_TTY '
  sudo systemctl stop wstunnel_ssh
  sudo cp /tmp/wstunnel/wstunnel /usr/local/bin
  sudo chmod +x /usr/local/bin/wstunnel
  rm -rf /tmp/wstunnel/
  sudo mv /tmp/wstunnel_ssh.service /etc/systemd/system/
  sudo systemctl daemon-reload
  sudo systemctl enable wstunnel_ssh
  sudo systemctl start wstunnel_ssh

  if sudo sshd -T | grep -i "PasswordAuthentication yes"
    then echo "ВНИМАНИЕ: Рекомендуется отключить SSH-подключения к серверу с помощью пароля и оставить вход по ключам."
  fi
  '
  echo "wstunnel и служба созданы и запущены"

# Если бинарник есть, то только создаем службу
else
  echo "Создаю службу wstunnel_ssh на сервере..."
  SSH_TTY '
  sudo systemctl stop wstunnel_ssh
  sudo mv /tmp/wstunnel_ssh.service /etc/systemd/system/
  sudo systemctl daemon-reload
  sudo systemctl enable wstunnel_ssh
  sudo systemctl start wstunnel_ssh
  
  if sudo sshd -T | grep -i "PasswordAuthentication yes"
    then echo "ВНИМАНИЕ: Рекомендуется отключить SSH-подключения к серверу с помощью пароля и оставить вход по ключам."
  fi
  '
  echo "Служба wstunnel_ssh на сервере запущена"
fi  

# TODO

# Общие команды для SSH_TTY в обоих случаях вынести в функцию или другую конструкцию для компактности

# Добавить проверку наличия службы

# Изменить проверку grep в .ssh/config, чтобы случайно не захватило закомментированный (но не добавлять отдельное исключение хэштега, это костыль)

# Добавить ввод аргументом маршрута в nginx, принимающего соединения wstunnel (проверку пока не будем делать, сложно)


# elif [[ $DOMAIN_CODE == "404" ]]; then
#  echo "Error 404. Роутер или сервер отключены, либо проблема сети или настроек"
#  Добавить проверку на стандартную Keenetic заглушку (шрифт Roboto 400 + <title>Error</title>) отдельно от кодов (сложно)

# Добавить проверку wstunnel на клиенте в client_side.sh

# Переписать проверку http-кодов на case

# идемпотентность
