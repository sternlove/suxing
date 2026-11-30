# 拾阶 · 学有所阶

按学习者水平（负基础 → 零基础 → 熟练 → 精通 → 专家）自适应呈现的学习工作台。

- 六个板块：学习台、联系总结、自习室、神经网络、历史、个人中心
- 前端：Vite + React 19 + TypeScript + Framer Motion + PWA
- 后端：Hono + `node:sqlite`（零编译依赖）+ JWT
- 单仓结构：`apps/web` / `apps/server` / `packages/shared`

---

## 一、本地运行

```bash
npm install
npm run dev
```

| 地址 | 用途 |
|---|---|
| http://localhost:5173 | 前端（手机连同一 Wi-Fi 用电脑局域网 IP:5173） |
| http://127.0.0.1:8787 | 后端 API |
| `apps/server/data/app.db` | SQLite 数据库（所有学习数据都在这一个文件里） |

> Windows 防火墙可能拦截 5173 端口：第一次手机访问时允许一次即可。

---

## 二、环境变量（生产部署必须设置）

| 变量 | 默认值 | 说明 |
|---|---|---|
| `JWT_SECRET` | `dev-only-secret-change-before-deploy` | **生产必须改成随机长字符串**，否则任何人可伪造登录 |
| `APP_TZ` | `Asia/Shanghai` | 学习日/打卡按此时区计算 |
| `DB_PATH` | `apps/server/data/app.db` | 数据库文件路径，可指到备份盘 |
| `PORT` | `8787` | 后端端口 |
| `SEARXNG_URL` | 空（不启用） | 自建 SearXNG 实例地址（如 `http://127.0.0.1:8888`）。设置后联网搜索优先走它的 JSON API，失败自动回退 Bing/百度网页抓取 |

生成随机密钥（任选一）：

```bash
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

---

## 三、生产构建

```bash
npm run build        # 产出 apps/web/dist（含 PWA manifest 与 Service Worker）
npm run preview      # 本地预览生产构建 → http://localhost:4173
```

构建产物结构：`dist/index.html`、`dist/assets/*`、`dist/manifest.webmanifest`、`dist/sw.js`。

---

## 四、部署路线 A：云服务器（推荐，最省心）

### 1. 买服务器
- 阿里云 / 腾讯云「轻量应用服务器」，**2 核 2G、Ubuntu 22.04** 起
- 新用户通常 ¥60~100/年

### 2. 装 Node（要求 ≥ 24；Node 22 需加 `--experimental-strip-types`）

```bash
curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash -
sudo apt-get install -y nodejs
node -v   # 应输出 v24.x
```

### 3. 上传代码（二选一）

```bash
# 方式一：git（先把项目推到自己仓库）
git clone <你的仓库地址> /srv/shijie
# 方式二：scp 打包上传
scp -r 拾阶目录 root@服务器IP:/srv/shijie
```

### 4. 安装依赖并构建

```bash
cd /srv/shijie
npm ci
npm run build
```

### 5. 后端常驻（pm2）

```bash
sudo npm i -g pm2
cd /srv/shijie
JWT_SECRET=<你的密钥> pm2 start "node apps/server/src/index.ts" --name shijie-api
pm2 save
pm2 startup   # 按提示执行它输出的命令，开机自启
```

> pm2 启动时不会带上环境变量，可改用 ecosystem 文件：
> `pm2 start ecosystem.config.cjs`，内容见文末附录（已含 `SEARXNG_URL`）。

> 可选：装 Docker 并按第六节启动 SearXNG，联网搜索会更稳定；不装则回退 Bing/百度抓取。

### 6. Nginx 反代 + 静态托管

```nginx
server {
    listen 80;
    server_name your-domain.com;   # 没有域名就写服务器 IP

    root /srv/shijie/apps/web/dist;
    index index.html;

    location /api/ {
        proxy_pass http://127.0.0.1:8787;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
    }

    # PWA 需要正确的缓存策略
    location /sw.js {
        add_header Cache-Control "no-cache";
    }

    location / {
        try_files $uri /index.html;
    }
}
```

```bash
sudo apt install -y nginx
sudo ln -s /etc/nginx/sites-available/shijie /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx
```

### 7. HTTPS（PWA 安装到手机桌面必须 HTTPS）

```bash
sudo apt install -y certbot python3-certbot-nginx
sudo certbot --nginx -d your-domain.com
```

### 8. 手机安装 PWA
- Android Chrome：地址栏菜单 →「添加到主屏幕」
- iPhone Safari：分享 →「添加到主屏幕」

---

## 五、部署路线 B：家庭电脑 + 内网穿透（零成本）

适合：手边有常开电脑，不想花钱买服务器。

1. 本机按「本地运行」把服务跑起来
2. 装 Cloudflare Tunnel：

```bash
winget install Cloudflare.cloudflared      # Windows
cloudflared tunnel login
cloudflared tunnel create shijie
cloudflared tunnel route dns shijie shijie.yourdomain.com
cloudflared tunnel run --url http://localhost:5173 shijie
```

3. 手机访问 `https://shijie.yourdomain.com` 并「添加到主屏幕」

> 注意：前端 5173 是 Vite 开发服务器，生产环境请用 `npm run build` + `npm run preview`（4173）或 Nginx 托管 `dist`，再把 tunnel 指向那个端口。

---

## 六、联网搜索说明

搜索优先级：**SearXNG（自建，推荐）→ Bing 网页抓取 → 百度网页抓取**。

仓库自带配置目录 `searxng/`（已开启 JSON 输出、中文界面，并按国内网络选好引擎），直接挂载启动即可：

```bash
# 端口只绑本机：后端自己访问就够，其他人用拾阶不需要直连 8888。
# 云服务器上尤其不要写成 -p 8888:8080，公网可达的 SearXNG 会被扫描滥用，
# 上游引擎（Bing）会封掉服务器 IP。
docker run -d --name searxng -p 127.0.0.1:8888:8080 --restart unless-stopped \
  -v "$(pwd)/searxng/settings.yml:/etc/searxng/settings.yml" \
  -v "$(pwd)/searxng/data:/var/cache/searxng" \
  searxng/searxng
# 仅家庭局域网内想让家人直接打开 SearXNG 网页时，才改成 -p 8888:8080
```

> 国内网络注意（2026-11 实测）：
> - Docker Hub 直连不通，需配置镜像加速，或从镜像站拉取后改名：
>   `docker pull docker.m.daocloud.io/searxng/searxng && docker tag docker.m.daocloud.io/searxng/searxng searxng/searxng`
> - SearXNG 默认引擎（DuckDuckGo / Google / Qwant 等）全部超时，默认返回 0 条。
>   `searxng/settings.yml` 已启用 Bing（`base_url: https://cn.bing.com`）并停用不可达引擎；
>   百度（安全验证页）和搜狗（引擎崩溃）也一并停用。
> - 海外服务器可以反过来：把 Google / DuckDuckGo 等重新启用，结果更全。
> - **部署到新机器前先换掉 `searxng/settings.yml` 里的 `secret_key`**，
>   生成：`openssl rand -hex 32`（该文件已入 git，不能各环境共用一个）。

然后给后端注入环境变量 `SEARXNG_URL=http://127.0.0.1:8888` 并重启（Windows 可用
`setx SEARXNG_URL http://127.0.0.1:8888` 永久写入用户环境变量，之后新开的终端才会生效）。
SearXNG 不可用时自动回退 Bing/百度抓取，功能不中断。

---

## 七、数据备份（重要）

所有学习数据都在一个 SQLite 文件里：

```bash
cp apps/server/data/app.db ~/backup/app-$(date +%F).db
```

服务器上建议每天定时拷贝一次：

```bash
crontab -e
# 每天 3:00 备份
0 3 * * * cp /srv/shijie/apps/server/data/app.db /srv/backup/app-$(date +\%F).db
```

---

## 八、常见问题

| 现象 | 原因 | 处理 |
|---|---|---|
| 手机打不开 5173 | 防火墙 | Windows 防火墙放行 Node，或云服务器安全组放行端口 |
| 登录后刷新掉线 | `JWT_SECRET` 每次重启变了 | 固定环境变量 |
| 打卡日期不对 | 服务器时区不是北京时间 | 设置 `APP_TZ=Asia/Shanghai` |
| PWA 装不上 | 不是 HTTPS | 配证书（路线 A 第 7 步） |
| 数据库锁 | 两个进程同时写同一文件 | 只跑一个后端实例 |

---

## 附录：pm2 ecosystem 配置

```js
// ecosystem.config.cjs
module.exports = {
  apps: [
    {
      name: 'shijie-api',
      script: 'apps/server/src/index.ts',
      cwd: '/srv/shijie',
      interpreter: 'node',
      node_args: '--disable-warning=ExperimentalWarning',
      env: {
        JWT_SECRET: '替换成你的随机密钥',
        APP_TZ: 'Asia/Shanghai',
        PORT: '8787',
        // 启动了 SearXNG 才填；没启动就删掉这一行，否则每次搜索都先多一次失败请求再回退
        SEARXNG_URL: 'http://127.0.0.1:8888',
      },
    },
  ],
};
```
