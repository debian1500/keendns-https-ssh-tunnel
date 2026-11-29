0. Запустить HTTPS-сервер Nginx и присвоить ему отдельный KeenDNS-домен через веб-панель (включить облачный режим)

1. Скачать, распаковать и скопировать в `/usr/local/bin` бинарник wstunnel:

```
mkdir ~/services/wstunnel
cd ~/services/wstunnel
wget https://github.com/erebe/wstunnel/releases/download/v11.1.0/wstunnel_11.1.0_linux_amd64.tar.gz
tar -xf wstunnel_11.1.0_linux_amd64.tar.gz
cp wstunnel /usr/local/bin
chmod +x /usr/local/bin/wstunnel
```
(на клиенте тоже)

----
2. Добавить отдельный маршрут в Nginx:
```
# Отдельный маршрут для SSH-туннеля
  location /ssh-tunnel {

        # Перенаправляем на wstunnel на сервере
        proxy_pass http://127.0.0.1:8080; 
        
        # Меняем версию на 1.1, так как по умолчанию работает 1.0, не имеющая механизма смены протокола - Upgrade
        proxy_http_version 1.1;


        # Берём значение заголовка Upgrade из клиентского запроса, где написано "Websocket" + запрещаем менять этот заголовок, так как по умолчанию прокси-серверы удаляют его при передаче дальше
        proxy_set_header Upgrade $http_upgrade;

        # Указываем не закрывать соединение после ответа, а перевести его в режим нового протокола
        proxy_set_header Connection "Upgrade";
    
        # Доменное имя
        proxy_set_header Host $host;

        # Таймаут 24 часа
        # По умолчанию Nginx ждёт 60 секунд, и при простое (когда в консоли ничего не происходит) он разорвёт соединение с кодом 504 Gateway Timeout
        proxy_read_timeout 86400;
    }
}
```

3. Запустить туннель на сервере: слушаем на 8080, передаём на 22:
`wstunnel server ws://127.0.0.1:8080 --restrict-to 127.0.0.1:22`

Либо по желанию создать systemd-службу и запустить:
```
sudo tee /etc/systemd/system/wstunnel_ssh.service << "EOF"
[Unit]
Description=WSTunnel SSH tunnel
After=multi-user.target

[Service]
Type=simple
ExecStart=/usr/local/bin/wstunnel server ws://127.0.0.1:8080 --restrict-to 127.0.0.1:22

[Install]
WantedBy=multi-user.target
EOF
sudo systemctl enable wstunnel_ssh && sudo systemctl start wstunnel_ssh
```


4. Подключиться с клиента:
`ssh -o ProxyCommand="wstunnel client --log-lvl=off --restrict-http-upgrade-path-prefix ssh-tunnel -L stdio://127.0.0.1:22 wss://web.nickname.crazedns.ru" user@127.0.0.1 -i ~/.ssh/my_server`

5. Для удобства добавить в конфиг `~/.ssh/config`:

```
Host my_server-ws
    HostName 127.0.0.1
    User user
    IdentityFile ~/.ssh/my_server
    ProxyCommand wstunnel client --log-lvl=off --restrict-http-upgrade-path-prefix ssh-tunnel -L stdio://%h:%p wss://web.nickname.crazedns.ru
```

---
**Разбор:**
- `-o ProxyCommand="wstunnel client ..."` - *"команда внутри команды"* - `ssh` вместо своих стандартных флагов начинает "слушаться" `wstunnel`, при этом тот будет работать, только пока работает `ssh`, и нет надобности держать его запущенным отдельно
        
- `--log-lvl=off` - отключаем логирование, хотя необязательно
- `--restrict-http-upgrade-path-prefix ssh-tunnel` - указываем через этот флаг маршрут на нашем HTTPS-сервере
    так как использование адреса вида `wss://domain.com/route` не сработает, нужно указывать именно корень

- `-L stdio://127.0.0.1:22` - вот эта страшная на первый взгляд команда "гоняет" трафик между `ssh` и `wstunnel` прямо через сырой `stdin/stdout`.
При этом эта команда указывает именно серверу перегонять на локальный 22 порт - **важно не запутаться**, так как 22 порт клиента здесь особо и не участвует, так как здесь мы не выступаем как сервер.

*Так же можно сделать и более классическим способом с 2222:127.0.0.1:22, но текущий способ более эффективный, и можно сказать, экономный*

- `wss://web.nickname.crazedns.ru` - наш HTTPS-домен *(KeenDNS)*.
        WSS-протокол вместо стандартного HTTPS нужен, чтобы `wstunnel` понимал - после TLS-рукопожатия нужно сделать HTTP Upgrade и превратить соединение в двухсторонний поток *(вспомним про разницу логики HTTPS и SSH)*, а не просто запросить веб-страницу.

- `user@127.0.0.1` - это здесь нужно лишь формально + указать имя пользователя.


