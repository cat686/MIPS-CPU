# NSCSCC 2026 个人赛初赛 MIPS SoC 提交

本项目为MIPS SoC 设计。目标器件为 `xc7a200tfbg676-2`，RTL 顶层模块为
`thinpad_top`，定义在 `src/soc/contest_top.v`。

## 提交内容

```text
.
├─ asm/                         # 初赛保留官方双架构模板，不启用汇编编译
│  ├─ Makefile_la
│  ├─ Makefile_mips
│  └─ user-sample.s
├─ run_vivado/
│  ├─ constraints/
│  │  └─ thinpad_top.xdc        # ThinPAD 板级与时序约束
│  ├─ flow/                     # 官方受控流程，未修改
│  └─ simulation/               # 官方仿真支撑文件
├─ src/
│  ├─ soc/                      # Vivado 可直接读取的 RTL
│  └─ vivado_cannot/            # 当前无额外生成型 HDL 工程
└─ design.pdf                   # 设计说明文档
```

本设计不使用 Xilinx IP，因此 `src/soc/xilinx_ip/` 仅保留模板占位文件。

## 设计概述

- 32 位小端 MIPS 处理器，支持比赛规定的 34 条指令和分支/跳转延迟槽；
- 双发射流水线，包含相关检查、数据转发、停顿传播和 BTB 分支预测；
- 1 KiB 四路组相联 ICache 与 1 KiB 八路组相联写穿 DCache；
- BaseRAM/ExtRAM 仲裁、kseg0/kseg1 地址别名和未映射访问确定应答；
- 50 MHz、9600 baud、8N1 直连 UART；
- 乘法器由 RTL 推断，不依赖旧器件网表或预综合检查点。

## 地址映射

| 虚地址 | 物理目标 | 行为 |
|---|---|---|
| `0x80000000–0x803fffff` | BaseRAM 4 MiB | 指令和数据直接访问 |
| `0xa0000000–0xa03fffff` | BaseRAM 4 MiB | kseg1 非缓存别名 |
| `0x80400000–0x807fffff` | ExtRAM 4 MiB | kseg0，数据读缓存、写穿 |
| `0xa0400000–0xa07fffff` | ExtRAM 4 MiB | kseg1 非缓存别名 |
| `0xbfd003f8` | UART 数据 | `LB` 接收、`SB` 发送 |
| `0xbfd003fc` | UART 状态 | bit0：TX 空闲；bit1：RX 有效 |


