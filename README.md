# 给 1Panel OpenResty 编译 brutal-nginx-rs

本仓库为 [1Panel OpenResty](https://hub.docker.com/r/1panel/openresty/tags) 提供 [brutal-nginx-rs](https://github.com/plusls/brutal-nginx-rs) 的非官方 Linux 动态模块。每个压缩包包含一个同时支持 HTTP 和 stream 的 `ngx_brutal_rs_module.so`。

[下载模块](https://github.com/Keviince/brutal-nginx-rs-1panel/releases) · [查看构建记录](https://github.com/Keviince/brutal-nginx-rs-1panel/actions/workflows/watch.yml) · [上游配置示例](https://github.com/plusls/brutal-nginx-rs#样例配置)

## 选对压缩包

先在运行 1Panel 的服务器上查镜像完整标签和架构。将 `容器名` 换成实际名称。

```sh
docker ps --format '{{.Names}}  {{.Image}}' | grep openresty
docker inspect --format '{{.Config.Image}}' 容器名
docker exec 容器名 uname -m
```

在 [Releases](https://github.com/Keviince/brutal-nginx-rs-1panel/releases) 中按**完整镜像标签**选择版本，包括结尾的打包序号和系统代号。展开 **Assets**，下载对应架构的 `brutal-*.tar.gz` 和 `SHA256SUMS`，无需登录 GitHub。GitHub 自动生成的 `Source code` 包不含编译好的模块。

[`1.31.9.1-2-1-noble`](https://github.com/Keviince/brutal-nginx-rs-1panel/releases/tag/1panel-1.31.9.1-2-1-noble-50ac1a759ee92966) 对应以下两个包。

| uname -m | 下载文件 |
| --- | --- |
| x86_64 | `brutal-1.31.9.1-2-1-noble-linux-amd64.tar.gz` |
| aarch64 | `brutal-1.31.9.1-2-1-noble-linux-arm64.tar.gz` |

同一标签可能被重新推送。Release 说明列出两个架构各自的镜像摘要，包内 `BUILDINFO.txt` 还记录了编译参数。自定义编译的 OpenResty 可能与官方镜像不同，请在目标容器中再次执行配置检查。

## 加载模块

1. 在空目录中解压相应架构的包，运行 `sha256sum -c SHA256SUMS`。要校验整个压缩包，可从 Release 另下载 `SHA256SUMS`，放在压缩包旁并在解压前执行 `sha256sum -c --ignore-missing SHA256SUMS`。压缩包内外的同名校验文件请分目录存放。
2. 对照 [1Panel 的卷映射](https://github.com/1Panel-dev/appstore/blob/3e4497c617126a7215008f94789806d928cdc4ca/apps/openresty/1.31.9.1-2-1-noble/docker-compose.yml) 和实际容器挂载。使用这套映射时，把 `ngx_brutal_rs_module.so` 放进 OpenResty 应用目录下的 `modules/`。若已有旧版，请备份并用新文件替换，避免原地写入正在使用的动态库。
3. 若主配置在全局已包含 `modules-enabled/*.conf`，在宿主机的 `conf/modules-enabled/brutal.conf` 中写入下面一行。已有加载指令时不要重复添加。

```nginx
load_module /usr/local/openresty/nginx/modules/1panel/ngx_brutal_rs_module.so;
```

4. 用 `docker exec 容器名 openresty -t` 检查实际配置。检查失败时恢复备份并保持现有进程运行。首次加载通过后可重载，替换已加载的同名模块时请在维护窗口重启 OpenResty，让进程加载新文件。
5. 按上游示例在所需的 HTTP 或 stream 配置中设置 `brutal on;` 和 `brutal_rate`（字节/秒）。加载模块本身不会为所有连接开启 Brutal。

**宿主机要求**　内核须支持 TCP Brutal 及 `TCP_BRUTAL_PARAMS = 23301`。可用 `cat /proc/sys/net/ipv4/tcp_available_congestion_control` 确认算法列表，开启后用 `ss -tnpi` 检查目标连接。CI 验证动态模块加载及指令解析，无法验证你的服务器内核和实际流量。

## 自动构建规则

- GitHub Actions 每 6 小时检查 [1panel/openresty 镜像标签](https://hub.docker.com/r/1panel/openresty/tags)，计划时间为北京时间 02:17、08:17、14:17 和 20:17。GitHub 排队可能导致延迟。
- 从 `1.31.9.1-2-1-noble` 开始，扫描 2026-12-26 起推送的正式版本，忽略 `latest` 以及单架构后缀标签。如果一次出现多个版本，分别构建。完整标签、任一架构摘要或模块提交变化时生成新 Release，成功发布后跳过，未发布的版本下次自动重试。
- [ci/discover.py](ci/discover.py) 固定 [brutal-nginx-rs 提交](https://github.com/plusls/brutal-nginx-rs/commit/6f4a4ec1e123827427bfe8deb61dbca0da99c6f8)，升级模块时核对上游变更再修改 `MODULE_SHA`。不会自动跟随 master。
- [ci/build.sh](ci/build.sh) 读取目标镜像的 `openresty -V`，验证 [OpenResty 源码签名](https://openresty.org/en/download.html)，用对应版本的 OpenResty 补丁源码和功能选项生成头文件。公钥指纹为 `25451EB088460026195BD62CB550E09EA0E98066`。签名密钥或标签格式发生变更时请核对官方信息后更新脚本。
- 两台原生 Linux 运行器分别构建模块，在对应镜像中执行 [HTTP 和 stream 配置测试](ci/test.conf)。两个架构都通过后，工作流才会公开发布下载包。工作流不会连接你的服务器、安装模块或重启服务。

## 工作流维护

- **计算额度**　本公开仓库使用 GitHub 标准运行器 `ubuntu-24.04` 和 `ubuntu-24.04-arm`。按 [GitHub 计费规则](https://docs.github.com/en/billing/concepts/product-billing/github-actions)，这两种运行器在公开仓库中免费，不扣账户的 Actions 计算额度。
- **恢复定时检查**　公开仓库连续 60 天无仓库活动时，GitHub 会[自动停用定时工作流](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/disable-and-enable-workflows)。维护者可打开 [Actions → 1Panel OpenResty](https://github.com/Keviince/brutal-nginx-rs-1panel/actions/workflows/watch.yml)，点击 **Enable workflow** 恢复。要立即检查一次，可再手动运行并留空 `tag`。
- **手动补编**　有仓库写权限的维护者可点击 [Run workflow](https://github.com/Keviince/brutal-nginx-rs-1panel/actions/workflows/watch.yml)，选择 `main`，在 `tag` 中填写完整镜像标签。已发布的组合会跳过。旧镜像若使用不同的 libc 或缺少所需功能，可能无法通过验证。
