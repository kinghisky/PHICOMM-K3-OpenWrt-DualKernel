# NAND 安全

不修改分区表，不包含写闪存命令。重新采集 K3 的 `/proc/mtd`、DTS、镜像格式和升级处理逻辑后逐项核对。`linux`、`ubi` 有可能是 firmware 区域的子映射，不应与顶层分区重复相加。

严禁自动执行 `mtd write`、`nandwrite`、`ubiformat`、`flash_erase` 或强制 sysupgrade。不得覆盖 bootloader、NVRAM、校准数据。
