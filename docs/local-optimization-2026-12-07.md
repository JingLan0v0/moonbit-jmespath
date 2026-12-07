# 本地优化验证记录

> This file records the local stage before upload. The subsequent publication is recorded in [acceptance evidence](acceptance.md).

记录日期为 2026-12-07。

## 基线与当前候选

远端 main 基线为 0b50f6efaf29d63302c012705172920c090aa2d1。本轮代码提交为 d0b0bcc4d978b2cf4c2844f011e7b6047109bd90。
本地候选版本为 0.1.40。GitHub 和 Mooncakes 中的上一已发布版本为 0.1.39。
本轮交付仅含本地提交、测量、测试和离线发布预检。

## 改动

函数实参求值使用一次分配的数组映射，保留从左到右的求值、错误位置与资源计费。

## 测量

在同一个 Node.js 进程中加载两份 Release 产物。输入和准备步骤相同，预热 1,000 次后进行 31 批交替顺序采样。计时覆盖 API 操作，JSON 解析等前置步骤位于计时之外。

| 样例 | 基线中位毫秒 | 候选中位毫秒 | 变化 |
| --- | --- | --- | --- |
| not_null-1-arguments | 0.384070 | 0.293970 | -23.46% |
| not_null-2-arguments | 0.505970 | 0.396690 | -21.60% |
| not_null-8-arguments | 2.765860 | 2.270730 | -17.90% |
| not_null-16-arguments | 3.151120 | 2.488090 | -21.04% |
| not_null-32-arguments | 11.145520 | 8.768610 | -21.33% |

使用的 Node.js 版本为 v24.14.0，CPU 为 Intel(R) Core(TM) i9-14900HX。
共完成 125 组基线与候选结果对照，结果一致。性能收益仅适用于这里列出的输入。
短操作的批间抖动较大，保留了全部原始样本。小样例的单次中位数变化不作为速度收益或通用吞吐承诺。

## 本轮实际执行

Debug 和 Release 各 143 项单元测试、892 条官方兼容用例、20,625 条相等性探测、8,207 条表达式组合探测、40,608 条工作预算边界探测均通过。26 项 Python 归档测试通过 25 项，Windows 权限相关符号链接测试跳过 1 项。

moon fmt --check、moon check、moon info、完整验证脚本和包构建均已执行。生成的公共 API 签名与基线相同。
发布前源码归档的 128 个文件与代码提交逐项一致，解包后的验证通过。
该代码归档 SHA-256 为 4efb1f1ed7eaee4ff66b25bdb078f2a1d05aa9b59b981e4fa678bd4e89c49253。此处绑定的是上述代码提交，后续纯记录提交会生成不同的本地包校验值。

## 环境问题与恢复

Git 网络克隆遇到证书凭据和连接重置问题。隔离副本由缓存 Git 对象创建，每个 HEAD 均与实时 GitHub main 的完整 SHA 核对一致。
MoonJMES 官方向量下载受到网络限制后，使用既有缓存中的 15 个文件重新执行本轮测试。每个文件的 SHA-256 均按仓库固定清单验证。
MoonTestShard 目录别名测试首次遇到 Windows EPERM。提权重试曾因自动审批额度限制未能执行，审批恢复后重新执行并通过。

## 复现与证据

本轮根目录为 C:\Users\XJY\Desktop\MoonBit现有项目\优化验证-20261207-184205。
在本轮根目录执行 node measure.mjs moonbit-jmespath 可重新测量。
执行 python -X utf8 local_verify.py moonbit-jmespath 可重新验证，目录别名测试需要允许本机创建目录联接。
原始采样与输入哈希位于 evidence/moonbit-jmespath-benchmark.json，输入文本位于 evidence/inputs，命令日志位于 evidence/moonbit-jmespath。
检查远端状态的记录位于 evidence/remote-state.json。
