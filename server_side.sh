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
