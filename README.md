# 给 1Panel OpenResty 编译 brutal-nginx-rs

[下载模块](https://github.com/Keviince/brutal-nginx-rs-1panel/releases) · [查看构建或手动补编](https://github.com/Keviince/brutal-nginx-rs-1panel/actions/workflows/watch.yml) · [上游模块与配置示例](https://github.com/plusls/brutal-nginx-rs)

## 选对压缩包

先在运行 1Panel 的服务器上查镜像完整标签和架构。将 `容器名` 换成实际名称。

```sh
docker ps --format '{{.Names}}  {{.Image}}' | grep openresty
docker inspect --format '{{.Config.Image}}' 容器名
docker exec 容器名 uname -m
```

按 **完整标签** 选 Release，包括结尾的打包序号和系统代号。例如 `1.31.9.1-2-1-noble` 对应下列两个包。

| uname -m | 下载文件 |
| --- | --- |
| x86_64 | `brutal-1.31.9.1-2-1-noble-linux-amd64.tar.gz` |
| aarch64 | `brutal-1.31.9.1-2-1-noble-linux-arm64.tar.gz` |

同一标签可能被重新推送。Release 说明和包内 `BUILDINFO.txt` 记录了实际测试的单架构镜像摘要和编译参数。自定义编译的 OpenResty 可能与官方镜像不同，请在目标容器中再次执行配置检查。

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

- GitHub Actions 每 6 小时检查 [1panel/openresty 镜像标签](https://hub.docker.com/r/1panel/openresty/tags)，计划时间为 UTC 00:17、06:17、12:17 和 18:17。GitHub 排队可能导致延迟。私有仓库会消耗 Actions 额度。
- 从 `1.31.9.1-2-1-noble` 开始，扫描 2026-12-26 起推送的正式版本，忽略 `latest` 以及单架构后缀标签。如果一次出现多个版本，分别构建。完整标签、任一架构摘要或模块提交变化时生成新 Release，成功发布后跳过，未发布的版本下次自动重试。
- [ci/discover.py](ci/discover.py) 固定 [brutal-nginx-rs 提交](https://github.com/plusls/brutal-nginx-rs/commit/6f4a4ec1e123827427bfe8deb61dbca0da99c6f8)，升级模块时核对上游变更再修改 `MODULE_SHA`。不会自动跟随 master。
- [ci/build.sh](ci/build.sh) 读取目标镜像的 `openresty -V`，验证 [OpenResty 源码签名](https://openresty.org/en/download.html)，用对应版本的 OpenResty 补丁源码和功能选项生成头文件。公钥指纹为 `25451EB088460026195BD62CB550E09EA0E98066`。签名密钥或标签格式发生变更时请核对官方信息后更新脚本。
- 两台原生 Linux 运行器分别构建模块，在对应镜像中执行 [HTTP 和 stream 配置测试](ci/test.conf)。只有两边都通过才发布到本私有仓库。不会连接服务器、安装模块或重启服务。
- 需要补编旧版本时，在 Actions → 1Panel OpenResty → Run workflow 选择 main，填完整镜像标签。留空按上述规则检测。已发布的组合不会重复打包。旧镜像若使用不同 libc 或不含所需功能，可能无法通过验证。
