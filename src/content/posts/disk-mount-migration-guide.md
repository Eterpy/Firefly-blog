---
title: 大盘鸡挂载迁移教程
published: 2025-12-20
pinned: true
description: 大盘机数据盘永久挂载 & 1Panel、Docker 迁移教程
tags: [VPS, 教程]
category: 教程
author: 恒久交替
draft: false

---
【本文首发于 IDC Flare】

最近购买了一些大盘鸡，发现几乎所有的机子数据盘都是需要手动挂载的，遂总结大盘鸡数据盘的挂载方式和`1Panel`以及`docker`的数据迁移。
### 挂载硬盘
这部分主要就是两部分：创建挂载点 + 设置永久挂载（开机自动挂载）

#### 查找数据盘
```bash
# 查找硬盘名称
lsblk
```
* 如何看结果？
    * 系统盘：通常是 `vda` 或 `sda`，这玩意下面已经有 `vda1` 这种分区，且挂载点是 `/` （看最后一行 `MOUNTPOINTS`）
    * 数据盘：通常是 `vdb`、`vdc` 或 `sdb`。如果它没有挂载点，且大小符合你购买的容量，那么它就是我们要找的盘。

**下文以数据盘名称 /dev/vdb 为例**

```bash
# 看一下对应的盘是否有子项，FSTYPE 是否已经存在
lsblk -f
```
所谓子项:
```bash
vdb     254:16   0 931.3G  0 disk 
└─vdb1  254:17   0 931.3G  0 part /mnt/data
```
这种就称为子项，即是否分了一个或多个区。示例里出现 `/mnt/data` 说明这块盘已挂载；如果你这里为空才是未挂载状态。

**如果分区 + 格式化都做完了，直接跳转到挂载点部分。**
**`mkfs.*` 会抹掉分区数据；如果盘里有数据或厂商已预装文件系统，也跳到挂载点部分。**

#### 格式化数据盘
**注意：如果硬盘大于 `2TB`，请使用 `parted` 工具进行 `GPT` 分区。**
如果 lsblk 显示该盘完全没有分区（没有子项），建议先创建一个分区：
```bash
sudo fdisk /dev/vdb
# n (新建) -> p (主分区) -> 1 (分区号) -> 回车 (默认起始) -> 回车 (默认结束) -> w (写入)
```
这里的`vdb`填你找出来的数据盘。

刷新分区表：
```bash
# 刷新分区表（partprobe 没有就用 partx）
sudo sh -c 'command -v partprobe >/dev/null && partprobe /dev/vdb || partx -u /dev/vdb'
lsblk
```
能看到分区就直接开始格式化：
```bash
# 格式化为 ext4 格式 （当然也可以 xfs）
sudo mkfs.ext4 /dev/vdb1
```
这里格式化是对分出来的区格式化。

#### 创建挂载点 + 永久挂载
```bash
# 创建挂载点
sudo mkdir -p /mnt/data
```
上面的`/mnt/data`请自行替换为你要挂载的点，为写作方便，请自行替换你想挂载的点，下文同。
（所谓挂载通俗地说就是找个文件夹然后指向你的硬盘）

```bash
# 运行这个
sudo blkid /dev/vdb1
```
这里也是去找你分出区的`UUID`，不然找出来的会是`PTUUID`（不要复制引号）。

```bash
# 修改配置文件，改之前备份
sudo cp /etc/fstab /etc/fstab.bak.mount
sudo nano /etc/fstab
```
在最后一行加上`UUID=刚才复制的UUID  /mnt/data  ext4  defaults,nofail,x-systemd.device-timeout=30  0  2`

`nofail` 的作用是挂载失败也不阻塞开机；但副作用是如果 `/mnt/data` 没挂上，`/mnt/data` 会变成系统盘上的普通目录，后续 `Docker` 可能会把数据写回系统盘，所以启动 `Docker` 前务必确认 `/mnt/data` 已挂载（见后文 `mountpoint` 检查）。

```bash
# 测试配置是否正确
sudo mount -a
```
没报错就证明成功！

### 迁移面板（以`1Panel`为例）
这部分主要就是通过软链接将 `1Panel` 的数据库、备份、应用配置搬到大盘。
#### 创建目录
```bash
# 创建分类目录
sudo mkdir -p /mnt/data/server-data
sudo mkdir -p /mnt/data/server-data/{docker,containerd}
```
这一步就是为了创建目标文件夹，请将`/mnt/data`替换为挂载点的路径，后面的路径也可以按需替换，为了演示方便我使用了`server-data`等。

**不要对 `/mnt/data` 整体执行 `chown -R`。 如果要给普通用户写入权限，请只对用户自己的子目录 `chown`，服务数据目录保持 `root:root`。**

#### 移动数据
```bash
# 停止服务
sudo 1pctl stop
```
```bash
# 移动原目录到数据盘
sudo rsync -avP /opt/1panel /mnt/data/server-data/
# 确认数据存在后，备份并移除原目录，没问题可以删备份
sudo mv /opt/1panel /opt/1panel.bak
```
迁移后确认实际目录结构是 `/mnt/data/server-data/1panel/*`
```bash
# 软链接
sudo ln -s /mnt/data/server-data/1panel /opt/1panel
```
这步就是让系统以为 `/opt/1panel` 还在原地，但其实我们已经将实际的数据转移到了其他地方，这就是**链接**。
```bash
# 重启
sudo 1pctl start
```

### Docker 彻底迁移
这部分是为了解决 `Docker` 镜像 (`daemon.json`) 和底层容器数据 (`containerd`) 占满系统盘的问题。

#### 彻底停止 Docker 服务
```bash
sudo systemctl stop docker.socket
sudo systemctl stop docker
sudo systemctl stop containerd
```
这里必须按顺序，防止自动重启。

#### 迁移 Docker 数据区
编辑`/etc/docker/daemon.json`，加入
```json
{
  "data-root": "/mnt/data/server-data/docker",
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "20m",
    "max-file": "3"
  }
}
```
这里`data-root`确保数据保存在数据盘；`log-driver`显式指定了日志文件存放的方式，避免和系统文件放在一起；`log-opts`避免了日志文件太大。
如果已有 `daemon.json`，把 `data-root` 和 `log` 配置合并进去，保持 JSON 语法正确。
```bash
# 迁移数据
sudo rsync -aHAX --numeric-ids -vP /var/lib/docker/ /mnt/data/server-data/docker/
```

#### 迁移 Containerd
```bash
sudo rsync -aHAX --numeric-ids -vP /var/lib/containerd/ /mnt/data/server-data/containerd/
```
在挂载之前，先备份 + 清空原系统盘目录：
```bash
sudo mv /var/lib/containerd /var/lib/containerd.bak
sudo mkdir -p /var/lib/containerd
```
确认一切没问题之后再`sudo rm -rf /var/lib/containerd.bak`

编辑 `/etc/fstab`，改之前检查：
```bash
sudo cp /etc/fstab /etc/fstab.bak.containerd
sudo mkdir -p /mnt/data/server-data/containerd /var/lib/containerd
# 确认数据盘是否已经挂上
mountpoint -q /mnt/data || { echo "/mnt/data 未挂载，停止"; exit 1; }
```
末尾增加:
```bash
/mnt/data/server-data/containerd /var/lib/containerd none defaults,bind,nofail 0 0
```
```bash
# 测试是否生效
sudo mount -a && sudo systemctl daemon-reload
```
```bash
# 重启服务，确认下/mnt/data是否已经挂载
mountpoint -q /mnt/data || { echo "/mnt/data 未挂载，停止"; exit 1; }
sudo systemctl start containerd
sudo systemctl start docker
```
如果你的发行版启用了 `socket` 激活，记得也启动它`sudo systemctl start docker.socket`

#### 检测是否生效
运行：
```bash
sudo systemctl restart docker
sudo docker info | grep "Docker Root Dir"
# 确认数据盘挂载
sudo mount | grep /mnt/data
# 确认 bind 生效
sudo mount | grep /var/lib/containerd
```
* 检查输出是否变成了 `/mnt/data/server-data/docker`。
* 检查容器是否正常运行，数据是否都在。

如果没问题就运行:
```bash
sudo mv /var/lib/docker /var/lib/docker.bak
```
没问题过两天给备份删了。

💡为什么要单独迁移`containerd`？
* `daemon.json` 管不到 `containerd` 的存储路径。如果不迁移它，系统盘依然会被镜像文件占一堆空间。使用 `Bind Mount` 是处理 Containerd 最稳妥的方法。