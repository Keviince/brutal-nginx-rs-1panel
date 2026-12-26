# brutal-nginx-rs for 1Panel OpenResty

从 [1Panel OpenResty 官方镜像](https://hub.docker.com/r/1panel/openresty/tags) 检测更新，按版本编译 [brutal-nginx-rs](https://github.com/plusls/brutal-nginx-rs) 动态模块。

- [下载编译好的模块](../../releases) · [查看构建记录](../../actions/workflows/watch.yml)
- 每 6 小时检查一次。两个架构均在对应镜像中通过 HTTP 和 stream 配置检查后，才发布 Release。不会自动修改服务器。
- 下载和镜像完整标签匹配的压缩包。x86_64 选 amd64，aarch64 选 arm64。宿主机内核还需要支持 TCP Brutal。
