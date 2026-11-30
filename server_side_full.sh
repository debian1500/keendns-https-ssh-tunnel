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

# Ищем алиас в конфиге
# Fw - ищет по "концу слова"
  if ! grep -Fw "Host $SSH_ALIAS" ~/.ssh/config &>/dev/null; then
    echo "Алиас $SSH_ALIAS не найден в ~/.ssh/config."
    exit 1
  fi

else
  usage
  exit 2 # Misuse
fi


# Проверяем соединение
if SSH_CMD -o BatchMode=yes -o ConnectTimeout=5 true &>/dev/null
 

then
  echo "SSH Connection Test: OK"
  # continue
else  
  echo "SSH Connection Test: Fail (exit code: $?)"
  exit 1
fi

# Проверяем настройки ssh-сервера
# sudo sshd -T использовать нежелательно чтобы не вводить пароль tty лишний раз
if SSH_CMD "grep -Fx 'PasswordAuthentication yes' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf" &>/dev/null; then
  echo "Внимание: рекомендуется отключить для безопасности авторизацию по паролю на сервере (/etc/ssh/sshd_config - PasswordAuthentication no)"
fi

# Проверяем наличие бинарника на сервере. Если нету - можно использовать булевую переменную (так как мы сделаем sudo-действия одной длинной командой чтобы не вводить пароль много раз, а лишь один раз)

export WSTUNNEL_EXIST=0
if SSH_CMD 'command -v wstunnel' &>/dev/null; then
  export WSTUNNEL_EXIST=1
  echo "Wstunnel: Already installed on server"
fi
#if [[ WSTUNNEL_EXIST -eq 0 ]]; then
# нам надо одним tty-вводом sudo-пароля сразу установить бинарник в /usr/local/bin + создать службу и запустить её


# Проверяем домен KeenDNS
export DOMAIN_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "https://${KEENDNS_DOMAIN}")

# debug
#export DOMAIN_CODE="$(echo $DOMAIN_CODE | head -1)"



if [[ $DOMAIN_CODE == "200" || $DOMAIN_CODE == "302" ]]; then
  echo "Domain curl request: OK ($DOMAIN_CODE)"
elif [[ $DOMAIN_CODE == "424" ]] ; then
  echo "Domain curl request: Error 424. Обновите прошивку роутера Keenetic"
  exit 1


#elif [[ $DOMAIN_CODE == "404" ]]; then
#  echo "Error 404. Роутер или сервер отключены, либо проблема сети или настроек"
#  Добавить проверку на стандартную Keenetic заглушку (шрифт Roboto 400 + <title>Error</title>) отдельно от кодов
else
  echo "Domain curl request: Error $DOMAIN_CODE"
  exit 1
fi


#!/usr/bin/env bash
# bash, так как самый универсальный и нейтральный вариант
# set -e уберем на время отладки
# Выходим при ошибках 


# Теперь у нас ввод аргументами, а не хардкод
#SSH_IP="user@192.168.0.201"
#SSH_KEY="$HOME/.ssh/node-work"
# Не путать! Здесь нам действительно нужно раскрыть эту переменную на клиенте, а не на сервере



# 1. Установить бинарник
SSH_CMD '
mkdir -p "/tmp/wstunnel"
cd "/tmp/wstunnel"
wget https://github.com/erebe/wstunnel/releases/download/v11.1.0/wstunnel_11.1.0_linux_amd64.tar.gz
tar -xf "wstunnel_11.1.0_linux_amd64.tar.gz"
'


# 2. Создаем службу systemd
# Важно: в случае создания файла через heredoc+ssh, должно выглядеть так:
# ssh 'tee /file.txt' << 'EOF'
# а не ssh 'tee /file.txt << EOF'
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


# 3. Сразу одним вводом пароля копируем бинарник и запускаем службу
SSH_TTY '
sudo cp /tmp/wstunnel/wstunnel /usr/local/bin
sudo chmod +x /usr/local/bin/wstunnel
rm -rf /tmp/wstunnel/
sudo mv /tmp/wstunnel_ssh.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable wstunnel_ssh
sudo systemctl start wstunnel_ssh
'

# == Будущие доработки

# Обработка неправильного ввода (не только happy path)
# Ввод переменных как аргументов ($1, $2 и т.п.)

# - Позже добавить добавление маршрута в nginx default.conf файла
# PSEUDOCODE:
# export NGINX_CONF=$4
# insert "location /ssh-ws .... lorem ipsum" into $NGINX_CONF, before "}" and after "}" (вставляем между закрывающей скобкой предыдущего location и закрывающей скобкой server/)

# - Добавить предупреждение про отключение входа по паролю для безопасности

# - Добавить проверку - если HTTPS-запрос на домен возвращает 424, то обычно надо обновить прошивку на роутере
