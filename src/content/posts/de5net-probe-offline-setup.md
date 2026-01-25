---
title: 从 de5.net 域名下探针部分离线开始——服务器与 DNS
published: 2025-12-22
pinned: false
description: 二级域名无法解析问题解决与 DNS 解析的流程讲解
tags: [VPS, 域名, 教程, DNS]
category: 教程
author: 恒久交替
draft: false

---
【本文首发于IDC Flare】

### 问题发生
上周五打开 `Komari` 面板，想好好欣赏一下我的小鸡（bushi），发现8台机子里有3台显示离线。但奇怪的是：这3台`SSH`都能上，哪吒监控也显示在线 —— 也就是说服务器本身并没有宕机。估计是监控上报链路断了。
### 问题排查
先确定下服务还在运行吗，试着重启下: 
```bash
sudo systemctl status komari* --no-pager
sudo systemctl restart komari*
```
一看确实正在跑，但是日志能看出来`attempt`以及`Retrying`云云，估计是出问题了。
去看眼详细日志:
```bash
sudo journalctl -u komari* -n 200 --no-pager
```
一看日志反复出现: 
* `Failed to connect to WebSocket`
* `lookup xxxx.de5.net on xxxxx:53: no such host`

意思就是说: 
> 我想连 `xxxx.de5.net`这域名，但我问了 `DNS`，`DNS` 向我汇报：查无此域名，根本返回不了任何一个 `IP` 去连接。

然后去`dig @不同DNS xxxx.de5.net A/AAAA` 去比对，就能看到直接返回 `NXDOMAIN`，没有`NOERROR + 返回0个A/AAAA`记录的情况（后者意味着域名配置问题）。

然后得出结论：这大概率是 `DNS` 解析异常导致的离线！

### 基础知识
先讲点基础知识。
#### DNS 是什么？为什么要解析 DNS
`DNS` 可以类比为一个查号台。
* 你输入的域名（例如 `xxx.de5.net`）可以类比成联系人的名字。
* 真正通信要用 IP（例如 `x.x.x.x`v4 或 `x:x:...`v6）类比成联系人的号码。
* DNS 的工作就是把名字 → 电话号（IP）翻译出来。

没有 `DNS`，电脑就像只知道联系人名字但不知道联系人电话多少，自然连不上。

#### /etc/hosts 和 /etc/resolv.conf 是什么？
还是可以用打电话类比: 
* `/etc/hosts`：你手机里的通讯录
  强行写死：`某个域名 = 某个 IP`。只要写了，就直接访问就行，不需要问`DNS`
* `/etc/resolv.conf`：规定打电话时要问哪几个电话簿管理员（DNS 服务器）。里面的 `nameserver` 就是 `DNS` 服务器地址列表，而且**有访问顺序**：先问第一个。如果第一个 `DNS` 能连通但返回`NXDOMAIN`，系统通常会直接采信，不会再去问第二个 `DNS`！只有当第一个 `DNS` 彻底连不上（超时/网络错误）时，系统才会尝试去问下一个。
  这个文件是**systemd-resolved / resolvconf / netplan** 自动生成的，手改可能一会儿就被覆盖，可以参考其他教程进行彻底修改。
#### 相关名词
* **WebSocket**: 一种一直连接的（长连接的）通信方式，你可以理解成：一直保持通话，方便持续上报数据。离线节点日志里报了`WebSocket` 连接失败。服务器和客户端双方都可以随时互相发消息，非常适合实时监控数据上报。（全双工）

* **nameserver**: 就是机器配置里写的`DNS` 服务器是谁。也就是：你要去问哪台 `DNS` 机器帮你查域名。写在`/etc/resolv.conf`里。

* **递归 `DNS`**: 一个`nameserver`就是一个`递归 DNS`（比如 1.1.1.1 / 8.8.8.8）。它会一路问权威`DNS`，直到拿到最终地址。

* **权威 `DNS`**: “这个域名到底指向什么”的最终回答。它只负责回答它管理的那一段域名记录。递归 DNS 会去问它。

* **`A / AAAA`**
  * `A`：域名 → `IPv4`
  * `AAAA`：域名 → `IPv6`
  * 两条是不同查询的，所以可能出现`AAAA` 有结果但 `A` 没结果。

* **`NXDOMAIN` / `no such host`**
  * `NXDOMAIN`：`DNS` 返回这个域名不存在
  * `no such host`：系统报错解析不到 IP（因为`DNS`没办法解析出来最终地址，所以系统返回这个。（无能的`agent`bushi

* **`TTL`**: `DNS` 记录的缓存时间。`TTL` 没到期，递归 `DNS` 可能直接用缓存，不会重新问。

* **负缓存**: 如果某次查到 `NXDOMAIN`，递归 DNS 可能会缓存一段时间，导致修好了它也还继续说不存在。**即查不到也会缓存**。

* **委派**: 简单说就是：**上一级跟你说这块域名该去问谁**。因为这个解析域名是逐级解析的（见下文）。


#### 一台服务器解析域名的简化流程
1. 程序要访问 `xxx.de5.net`
2. 先查本机 `/etc/hosts`（找到了直接结束了）
3. 没命中 → 去问 `/etc/resolv.conf` 里的 `nameserver`（递归 `DNS`，例如 1.1.1.1）
4. 递归 `DNS` 自己去一路问：`root` → `.net`的权威 → `de5.net` 的权威 → 子域记录。这里从上一级权威`DNS`知道下一级权威`DNS`的过程就叫委派。
5. 拿到 IP → 回给服务器。
6. 程序用这个 IP 去连面板。

### 问题解决

#### 短期解决方案
先在一个能正常连接的机子上跑
```bash
getent ahosts xxx.xxx.de5.net
```
这个命令就是用上文所说的解析流程去解析域名，看最终能拿到什么 IP。
`dig` 是直接向 DNS 服务器发问，它不看 `/etc/hosts`。而 `getent` 模拟的是系统程序（例如 `curl`）的解析路径：先看 hosts，再看 DNS。
```bash
# 输出
xx:xxx:xx:xx STREAM
xxx.de5.net
xx:xxx:xx:xx DGRAM
xx:xxx:xx:xx RAW
```
* `xx:xxx:xx:xx`：这是解析出来的 IPv6 地址。
* `STREAM / DGRAM / RAW`：表示这同一个地址用于不同类型的网络套接字：

  * STREAM ≈ TCP
  * DGRAM ≈ UDP
  * RAW ≈ 原始套接字

然后思路就是: 直接去改`/etc/hosts`，实现域名和IP 的深度绑定。

```bash
# 备份
sudo cp /etc/hosts /etc/hosts.bak.$(date +%F_%T)
echo "xx:xxx:xx:xx xxx.de5.net" | sudo tee -a /etc/hosts
getent ahosts monitor.eternge.de5.net
sudo systemctl restart komari-agent
sudo journalctl -u komari-agent -n 30 --no-pager
```
如果某些机器 `IPv6` 出站不通，那就改用 `IPv4` 的 hosts。
#### 别依赖别人主域下分配的子域！
长期解决方案就是：别依赖别人主域下分配的子域！

用 `xxx.de5.net` 这种别人主域下分配的子域时，其实就是在域名解析链路里多递归了一层，而正是这一层，你是没办法控制的。只要：配置不同 / 某次变更出问题 / 某些地区网络到它不稳定等等等，那就会返回`NXDOMAIN`，然后被递归 `DNS` 负缓存。

也就是最开始的问题：一个机器说域名不存在，另一个机器正常，问题时好时坏，出鬼了。

推荐用：

* 用你自己的域名（比如 `xx.xyz`）
* 选一个你信得过、你能控制的权威 DNS（大善人）
* `A/AAAA` 自己统一维护。

### 为什么“只有 3 台离线”？为什么不同机器解析不一样？
答案可以类比为：**大家用的电话簿管理员不一样**。

* 那 3 台很可能同商家，默认 `nameserver` 都一样，而它对 `de5.net` 的解析异常，于是这 3 台一起中招。
* 其他在线机器用的 DNS 恰好能拿到 IPv6，所以没掉。
* 也有可能是缓存不同 / `Websocket`一直连着没断过。
* 甚至说同一个`DNS`也有可能解析到不同的结果！简单来说就是同一个 IP 其实在很多城市都有分身，你访问过去会被路由送到离你最近的那个分身（`Anycast`技术）。可能一个连到上海一个连到东京这样，如果缓存状态不同 / 网络路径不同 / 协议不同就会得到不一样的结果！

写在最后：欢迎捉虫！感觉自己写的有很多不一定正确的情况QWQ