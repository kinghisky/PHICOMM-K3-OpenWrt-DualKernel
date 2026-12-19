# bcm53xx Linux 6.18 移植任务

必须完成：
- OpenWrt 通用 Linux 6.18 补丁系列移植及冲突解决；
- bcm53xx target 补丁、Kconfig、Makefile、内核配置移植；
- BCM4709/K3 DTS 编译和节点审阅；
- NAND/UBI、坏块处理、rootfs mount 验证；
- K3 TRX/image recipe 与 sysupgrade 兼容性验证；
- BCM4366C0 PCIe、brcmfmac 固件加载和双频 AP 验证；
- 串口/恢复模式启动、冷启动、重启、网络和无线压力测试。

只修改 KERNEL_PATCHVER 不构成移植。没有完整补丁时脚本必须停止。
