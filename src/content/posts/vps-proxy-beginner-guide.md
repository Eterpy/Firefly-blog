---
title: 代理简易搭建教程
published: 2025-12-10
pinned: false
description: 简易搭建代理
tags: [VPS, 代理, 教程]
category: 教程
author: 恒久交替
draft: false

---
### Sing-box 一键脚本
```bash
bash <(curl -fsSL https://raw.githubusercontent.com/fscarmen/sing-box/main/sing-box.sh)
```
#### 脚本流程
1. 安装 Sing-box
2. XTLS + reality + hysteria2 （可多选）
3. 下面全部Enter

### Caddy 的安装
```bash
# 安装依赖
apt update
apt install -y debian-keyring debian-archive-keyring apt-transport-https curl gnupg

# 下载并保存 Caddy 的签名 key
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' \
  | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg

# 写入 Caddy 的软件源（文件名和 signed-by 路径要和上面的完全一致）
cat >/etc/apt/sources.list.d/caddy-stable.list <<'EOF'
deb [arch=amd64 signed-by=/usr/share/keyrings/caddy-stable-archive-keyring.gpg] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main
deb-src [arch=amd64 signed-by=/usr/share/keyrings/caddy-stable-archive-keyring.gpg] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main
EOF

# 权限设定
chmod o+r /usr/share/keyrings/caddy-stable-archive-keyring.gpg
chmod o+r /etc/apt/sources.list.d/caddy-stable.list

# 更新软件索引
apt update

# 安装 Caddy
apt install -y caddy

```
### 创建订阅目录和`sub.yaml`
```bash
mkdir -p /var/www/clash-sub
nano /var/www/clash-sub/sub.yaml
```

### 修改 Caddy 配置文件
```bash
nano /etc/caddy/Caddyfile
```
```bash
xxx.xxx.xxx {
    encode gzip

    root * /var/www/clash-sub
    file_server

    @sub {
        path /sub.yaml
    }
    handle @sub {
        header Content-Type text/yaml
        file_server
    }
}

```
```bash
systemctl reload caddy
```
### 检测连通性
```bash
curl -v https://xxx.xxx.xxx/sub.yaml
```

### 在 VPS 上展示节点列表
```bash
cat /etc/sing-box/list
```

### 创建分流规则
```bash
nano /var/www/clash-sub/sub.yaml
```

![代理对比](https://pic.eternge.de/2025/12/10/6939177d52c87.png)
