# EXP-0013 —— pnpm 严格隔离暴露上游漏声明依赖

- 日期：2026-11-12 ｜ 来源：T-186 构建上游渲染层 ｜ 关键词：pnpm, hoisting, 漏声明, 幽灵依赖, webpack Module not found

## 事件

构建 `main/src/vendor/lx-music-desktop` 的渲染层（webpack 5）：

```
ERROR in ./src/renderer/components/index.js 1:0-42
Module not found: Error: Can't resolve 'lodash/upperFirst'
ERROR in ./src/renderer/components/index.js 2:0-40
Module not found: Error: Can't resolve 'lodash/camelCase'
webpack 5.106.2 compiled with 2 errors in 22039 ms
```

但源代码里明确写着：

```js
import upperFirst from 'lodash/upperFirst'
import camelCase from 'lodash/camelCase'
```

而 `package.json` 里 **搜不到 lodash**（dependencies 与 devDependencies 都没有）。

## 根因：幽灵依赖（phantom dependency）

lodash 确实被安装了，但它只是**间接依赖**：

```
lodash@4.18.1
├─┬ @malept/flatpak-bundler@0.4.0
│ └─┬ app-builder-lib@26.18.0
│   └─┬ electron-builder@26.18.0  (devDependencies)
├─┬ html-webpack-plugin@5.6.8
└─┬ vue-eslint-parser@9.4.3
```

**上游能构建、我们不能**，差别在包管理器的 node_modules 布局：

| 包管理器 | node_modules 布局 | 间接依赖能否被直接 import |
| --- | --- | --- |
| npm / yarn（classic） | **扁平提升**（hoisting），间接依赖被摊到顶层 | **能**，于是漏声明被掩盖 |
| pnpm | **严格隔离**，顶层只暴露 package.json 声明的依赖 | **不能**，立刻暴露 |

也就是说：**这不是我们的环境问题，是上游一直存在但被 npm/yarn 掩盖的漏声明**。

## 处理

```
pnpm add -D lodash      # 补为显式 devDependency，不动任何源码
```

补完后重建即成功（`compiled successfully in 24218 ms`，0 error）。

## 通用 Checklist：引入任何上游项目时

1. **默认假定上游漏声明依赖**。`npm install` 能跑不代表依赖声明完整；
2. 用 pnpm 装一遍（严格隔离），**能立刻把幽灵依赖全部暴露**；
3. 报错 `Module not found: Can't resolve 'X'` 时，先区分两种可能：
   - **X 没装** → 正常缺依赖，装上即可；
   - **X 装了但没声明** → 幽灵依赖，**必须补进 package.json**（否则换环境又崩）；
4. 判断方法：`pnpm why X` 看它是不是只挂在他人名下（输出里没有本项目直接依赖它就是幽灵）；
5. 补声明要**记录在案**（vendor 是冻结的，改动需登记原因，本项目记在本文件与 PROVENANCE）。

## 与既有经验的关系

- 与 **EXP-0011**（200 但没数据）同族：**都是「看起来没问题」的失败**。
  EXP-0011 是协议层伪装成成功，本条是依赖层伪装成完整。
- 与 **EXP-0010**（渲染层静默中断）同族：都是**没有被检测到的缺失**。
- 共同对策：**换一个更严格的检查环境去照**（换包管理器 / 校验业务字段 / 断言 DOM 实质）。