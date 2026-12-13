# ips-choose — 设备选线

在 LuCI 里找到一台局域网设备，从下拉框选一条 WAN 线路，就能按 MAC 地址固定出口。新建的 IPv4 连接立即生效。

![设备选线界面](docs/screenshot.png)

截图待补。

## 它解决什么问题

家里同时接了电信和联通，平时由 mwan3 管理两条线路。有些设备需要单独安排出口。

- 电视盒子看视频，希望一直走联通。
- NAS 经常下载大文件，想让它走联通，给电信留出带宽。
- 游戏机只走电信，不随访问目的地换线。

用原生 mwan3 配置这类策略，需要逐条填写规则，按设备的源 IP 匹配。
一旦 DHCP 给设备换了 IP，原规则就匹配不到它了。

设备选线把设备清单和线路选择放在同一张表里。只要 MAC 地址不变，换 IP 后绑定仍然有效。

## 和 openwrt-isp-split 的关系

| 分流维度 | 语义 | 谁负责 |
| --- | --- | --- |
| 目的网段 | 访问哪里就选哪条线，例如访问电信 CDN 走电信 | `openwrt-isp-split` |
| 来源设备 | 哪台设备发起连接就按它的绑定选线，例如电视盒子走联通 | `ips-choose` |

两个插件可以同时使用。以访问同一个电信 CDN 为例，钉在联通的电视盒子走联通，未钉线的设备按目的网段分流走电信。
mwan3 已标记为旁路的流量仍然旁路。

## 特性

- 合并静态租约、动态租约和邻居表，列出局域网设备。
- 一个搜索框同时筛选备注名、设备名、IP 和 MAC。
- 点击备注名即可编辑，备注只保存在插件自己的配置里。
- 下拉框选线，选择“不钉”即可解除绑定。
- 使用独立的 nftables 表，只读 mwan3 和 DHCP 配置。

## 安装

适用于使用 apk 的 OpenWrt 25.12 及以上版本，依赖 `luci-base`、`rpcd` 和 `mwan3`。
安装前先确认 mwan3 已配置好各条 WAN 线路，且能正常分流。

### 方式一：用 apk 安装本地包

将安装包上传到路由器的 `/tmp/` 目录，在路由器上执行以下命令。
`ips-choose_<version>.apk` 是文件名占位符，请替换为实际文件名。

```sh
apk add '/tmp/ips-choose_<version>.apk'
```

安装脚本会启用并启动 ips-choose 服务，清理 LuCI 缓存并重新加载 rpcd。

### 方式二：从源码手动安装

将仓库中的 `root/` 和 `htdocs/` 上传到路由器上的同一目录，进入该目录后执行以下命令。
如果已有 `/etc/config/ips-choose`，下面的命令会保留现有配置。

```sh
apk add luci-base rpcd mwan3
mkdir -p /usr/lib/ips-choose /usr/libexec/rpcd /usr/share/luci/menu.d \
  /usr/share/rpcd/acl.d /www/luci-static/resources/view/ips-choose
[ -f /etc/config/ips-choose ] || cp root/etc/config/ips-choose /etc/config/ips-choose
cp root/etc/init.d/ips-choose /etc/init.d/
cp root/usr/lib/ips-choose/apply.sh /usr/lib/ips-choose/
cp root/usr/libexec/rpcd/luci.ips-choose /usr/libexec/rpcd/
cp root/usr/share/luci/menu.d/ips-choose.json /usr/share/luci/menu.d/
cp root/usr/share/rpcd/acl.d/ips-choose.json /usr/share/rpcd/acl.d/
cp htdocs/luci-static/resources/view/ips-choose/devices.js /www/luci-static/resources/view/ips-choose/
chmod 755 /etc/init.d/ips-choose /usr/lib/ips-choose/apply.sh /usr/libexec/rpcd/luci.ips-choose
/etc/init.d/ips-choose enable
/etc/init.d/ips-choose start
rm -f /tmp/luci-indexcache.*
rm -rf /tmp/luci-modulecache/
/etc/init.d/rpcd reload
```

## 使用

1. 登录 LuCI，打开 **网络 → 设备选线**。
2. 在顶部搜索框输入备注名、设备名、IP 或 MAC，找到目标设备。
3. 核对 MAC，在“当前线路”下拉框中选择 WAN 线路。页面会提示切换结果。
4. 从该设备新建 IPv4 连接验证出口。要恢复原有分流策略，选择“不钉”。

表格共有六列。

| 列名 | 用途 |
| --- | --- |
| 备注名 | 点击就地编辑，例如填“客厅电视盒子”，不会改写 DHCP 租约 |
| 设备名 | 查看路由器获取的设备名称 |
| IP | 辅助查找设备，地址变化不影响绑定 |
| MAC | 核对绑定对象，留意“随机MAC”徽标 |
| 当前线路 | 查看或更改绑定，选项来自检测到的 mwan3 线路 |
| 在线 | 查看设备的在线状态 |

### 设备清单从哪里来

插件按 MAC 合并三处信息。只看 DHCP 租约会漏掉自行设置静态 IP 的设备。

| 来源 | 提供的信息 |
| --- | --- |
| `uci show dhcp` | 静态租约，其中手动填写的名字通常最容易辨认 |
| `/tmp/dhcp.leases` | 动态租约，补充通过 DHCP 获取地址的设备 |
| `ip neigh` | 邻居表，补充未使用 DHCP 但已被路由器发现的设备，例如 NAS |

## 工作原理

### 在 mwan3 判定之后选线

插件创建独立的 nftables 表 `table inet ips-choose`，表内只有一条 `pin_lan` 链。
链挂在 `prerouting`，优先级为 `-148`，排在 mwan3 的 `mangle+1`（`-149`）之后。
这样，插件可以先检查 mwan3 的判定，再为已绑定的设备指定出口。

链首依次跳过四类流量。这里的 `return` 表示退出本链，保留原有标记。

1. 从非 LAN 接口进入的流量。
2. 非 IPv4 流量。
3. 目的地为路由器本机、广播或组播的流量。
4. mwan3 已判定为旁路的流量，示例中线路位段的值为 `0x3f00`。

**第四条保护了旁路访问。** 如果覆盖这个标记，发往光猫、Tailscale 或其他网段的流量可能被强制送往 WAN，导致设备无法访问这些地址。

### 按源 MAC 写入线路标记

下面以 LAN 接口 `br-lan`、mwan3 掩码 `0x3f00`、线路标记 `0x100` 为例。
规则由插件生成，无需手动添加。

```nft
table inet ips-choose {
    chain pin_lan {
        type filter hook prerouting priority -148; policy accept;

        iifname != "br-lan" return
        meta nfproto != ipv4 return
        fib daddr type { local, broadcast, multicast } return
        meta mark & 0x3f00 == 0x3f00 return

        ether saddr 02:00:00:00:00:01 counter meta mark set meta mark & 0xffffc0ff | 0x100 ct mark set ct mark & 0xffffc0ff | 0x100
    }
}
```

最后一条规则用 `ether saddr` 匹配源 MAC，同时更新数据包标记 `meta mark` 和连接标记 `ct mark`。
`0xffffc0ff` 用于清空线路位段，保留其他位，再写入所选线路的标记，例如 `0x100` 或 `0x200`。
实际标记由 mwan3 的线路配置决定。插件复用 mwan3 已有的 `ip rule` 和路由表完成选路。

### 配置与规则更新

绑定和备注保存在 `/etc/config/ips-choose`。插件只读 mwan3 和 DHCP 的 UCI 配置，不会与 mwan3 同时写入同一份配置。

更新时，插件先生成整张 ips-choose 表，用 `nft -c` 预检。
预检通过后，再用 `nft -f` 一次提交，原子替换整张表。

## 已知限制

- **仅处理 IPv4**。IPv6 流量不受本插件影响。
- **随机 MAC 会使绑定失效**。手机或电脑启用“私有 Wi-Fi 地址”后，地址一变就需要重新绑定。界面会显示“随机MAC”徽标，不会自动迁移规则。
- **二级路由或部分 Mesh 节点可能隐藏设备 MAC**。在二级路由的 NAT 模式下，主路由看到的是网关 MAC。绑定这个地址会影响共用该地址的所有下游设备。
- **已有连接可能继续走旧线路**。开启流量卸载（flow offloading）时，已有连接会使用缓存，重连后才切换。页面提示也会说明这一点。
- **钉线设备不参与 mwan3 故障转移**。指定线路假死时，设备会断网，需要手动改线或解除绑定。

## 常见问题

### 点了选线，为什么没生效？

先看页面是否提示选线成功，再确认测试的是新建的 IPv4 连接。
正在播放的视频或正在下载的任务可能仍在复用旧连接，断开后重连再试。

### 改了 MAC，为什么原规则失效了？

规则匹配的是旧 MAC。按新 MAC 找到设备并重新选线，再将旧条目改为“不钉”。
如果只是 DHCP 分配的 IP 变了，原绑定仍然有效。

### 钉线后访问不了光猫，怎么排查？

先改为“不钉”，确认原有路由能否访问光猫。
如果解除绑定后恢复，检查 mwan3 是否已将光猫网段标为旁路。
可运行 `nft list table inet ips-choose`，确认旁路判断位于 MAC 匹配之前。
只有已带旁路标记的流量才会被这条判断跳过。

### 路由器重启后，绑定和备注还在吗？

在。两者保存在 `/etc/config/ips-choose`。启用开机启动后，ips-choose 会在 mwan3 启动后根据保存的配置重建规则。

## 兼容性

| 组件 | 版本 |
| --- | --- |
| OpenWrt | 25.12 及以上，使用 apk |
| mwan3-nft | 3.6.x |
| Linux 内核 | 6.12 |

## 许可

采用 [MIT 许可证](LICENSE)。
