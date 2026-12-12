# 查询配置管理功能设计说明

**需求JIRA：**待补充

**涉及模块：**查询配置、租户管理、审批类型

**涉及端：**管理端、服务端

## 1 需求概览

### 1.1 目标与范围

将原先需要直接维护`query_config`、`query_config_detail`的查询范围配置改为页面化维护，并在租户、审批类型新增场景补齐跨环境一致的显式主键能力。

- 管理端在“审批类型”右侧增加“查询配置”菜单，提供配置查询、新增、编辑、删除以及明细查看、新增、删除能力。
- 页面不提供任意 SQL 执行入口，只通过结构化表单维护两张配置表中的业务数据；关联对象在页面上展示名称，不展示裸 ID。
- 租户新增、审批类型新增支持可选填主键 ID。填写时按填写值插入，未填写时继续使用数据库自增。
- 租户列表与详情展示租户ID；审批类型列表与详情展示审批类型ID。
- 本需求不新增表、字段、索引或数据迁移脚本，运行时由页面操作产生新增、修改和删除数据。

### 1.2 功能开发总览

| 系统 | 模块 | 功能 | 接口/URL | 是否开发 |
| --- | --- | --- | --- | --- |
| 管理端 | 查询配置 | 新增菜单与页面，支持配置查询、新增、编辑、删除和分页展示。 | `POST /query/config/pageList`、`/add`、`/update`、`/delete`；前端统一经`/api/jupiter-carpo-server/pt`网关。 | 开发 |
| 管理端 | 查询配置明细 | 展示范围类型、范围对象名称和创建时间；新增采用二级弹窗联动选择；删除增加配置归属校验。 | `POST /query/config/detail`、`/addDetail`、`/checkDetail`、`/workflowList`、`/deleteDetail`。 | 开发 |
| 管理端 | 租户管理 | 新增租户支持可选租户ID；列表展示租户ID；详情/编辑以只读方式展示。 | `POST /tenant/addTenant`新增可选字段`tenantId`。 | 开发 |
| 管理端 | 审批类型 | 新增审批类型支持可选审批类型ID；列表和详情展示审批类型ID。 | `POST /type/addType`新增可选字段`id`。 | 开发 |
| 服务端 | 查询配置 | 启用现有查询配置接口，增加重复范围检查、已发布流程图列表和明细归属删除；补齐名称回填。 | `/query/config/**`；新增`/checkDetail`、`/workflowList`，修改`/deleteDetail`。 | 开发 |
| 服务端 | 租户/审批类型 | 入口校验显式ID为正整数，Service 校验主键冲突，插入 SQL 按是否传值选择显式主键或自增。 | `/tenant/addTenant`、`/type/addType`。 | 开发 |

## 2 查询配置页面与交互

### 2.1 菜单、路由与页面入口

顶部导航在“审批类型”之后增加“查询配置”，路由为`/queryConfig`，默认进入`/queryConfig/list`。页面使用管理端现有布局、表格、分页、弹窗和消息提示组件，不新增独立前端框架或权限模型。

| 项目 | 配置 | 说明 |
| --- | --- | --- |
| 导航位置 | 审批类型右侧 | 保持现有顶部页签顺序，新增第 6 个页签“查询配置”。 |
| 页面路由 | `/queryConfig/list` | `/queryConfig`重定向到列表页。 |
| 前端 API 前缀 | `/api/jupiter-carpo-server/pt` | 查询配置请求必须携带开发环境网关统一前缀`/pt`，避免直接访问后端映射时返回 404。 |
| 后端基础映射 | `/query/config` | `QueryConfigController`实现现有`QueryConfigApi`。 |

### 2.2 配置维护与表字段映射

配置列表按配置代码、配置名称查询，分页参数遵循现有`PageModel`约束：`currentPage`为 1～200，`pageSize`为 1～100。列表展示配置代码、配置名称、配置描述、创建时间和操作列。

| 页面功能 | 页面行为 | 数据表与字段 | 接口 |
| --- | --- | --- | --- |
| 配置列表 | 按代码、名称筛选，支持分页。 | `query_config`：`id`、`query_config_code`、`query_config_name`、`query_config_desc`、创建/更新时间。 | `/pageList` |
| 新增配置 | 录入门槛：配置代码、配置名称必填；配置描述可选。 | 写入`query_config`；代码和名称分别做重复校验。 | `/add` |
| 编辑配置 | 配置代码只读；配置名称、描述可修改。 | 更新`query_config`的名称和描述，不改代码。 | `/update` |
| 删除配置 | 二次确认后删除配置及其全部明细。 | 事务内删除`query_config`和关联`query_config_detail`。 | `/delete` |
| 查看明细 | 打开明细弹窗并回填关联对象名称。 | 读取`query_config`、`query_config_detail`，再关联租户、服务、审批类型、业务类型、流程图。 | `/detail` |
| 新增明细 | 选择范围类型和层级对象后保存。 | 写入`query_config_detail`：`query_config_id`、`query_config_detail_type`、`query_config_detail_content`。 | `/addDetail` |
| 删除明细 | 确认后删除单条范围。 | 按明细ID和查询配置ID联合删除`query_config_detail`。 | `/deleteDetail` |

### 2.3 配置明细展示

明细表只展示“范围类型”“范围对象”“创建时间”和“删除”操作，不展示明细行中的裸 ID。范围对象按当前类型组装可读名称：

| 范围类型代码 | 页面名称 | 范围对象展示 | 关联对象失效时 |
| --- | --- | --- | --- |
| `t_tenant.id` | 租户 | 租户名称 | 租户信息已失效 |
| `service_id` | 服务 | 服务名称；无法取得服务名称时使用关联租户名称 | 服务信息已失效 |
| `t_type.id` | 审批类型 | 租户名称 / 审批类型名称 | 审批类型信息已失效 |
| `t_type_detail.id` | 业务类型 | 租户名称 / 审批类型名称 / 业务类型名称 | 业务类型信息已失效 |
| `workflow.id` | 流程图 | 租户名称 / 审批类型名称 / 流程图名称；名称缺失时兼容展示流程图代码 | 流程图信息已失效 |

明细弹窗宽度为 1080，表头“已配置范围”右侧展示明细数量和“新增明细”按钮。点击“新增明细”后打开独立二级弹窗，不继续在明细表内嵌表单。

### 2.4 新增明细弹窗与联动

新增明细弹窗先选择范围类型，再按层级选择范围对象。范围类型变化时清空已选租户/服务、审批类型、业务类型和流程图；租户变化时清空其下级选择。

| 范围类型 | 页面选择项 | 提交字段 | 联动规则 |
| --- | --- | --- | --- |
| 租户 | 租户 | `tenantId` | 直接保存所选租户ID。 |
| 服务 | 服务 | `serviceId` | 选项来源于带服务ID的租户记录，提交时将所选记录的服务ID写入`serviceId`。 |
| 审批类型 | 租户、审批类型 | `flowTypeId` | 先选租户，再加载该租户下审批类型。 |
| 业务类型 | 租户、审批类型、业务类型 | `busTypeId` | 租户加载审批类型，审批类型加载业务类型。 |
| 流程图 | 租户、流程图 | `workflowId` | 先选租户，再加载该租户已发布流程图。 |

审批类型下拉请求固定使用`pageSize: 100`，与现有`PageModel`的 1～100 校验保持一致，避免传入 1000 时被入口校验拦截。

### 2.5 新增明细与重复提示流程

<div class="flow-wrap">
<svg width="1100" height="500" viewbox="0 0 1100 500" role="img" aria-labelledby="detail-flow-title detail-flow-desc">
          <title id="detail-flow-title">新增查询配置明细与重复范围提示流程</title>
          <desc id="detail-flow-desc">从打开明细、选择范围、检查重复范围，到取消或继续保存，成功保存后关闭弹窗并刷新明细。</desc>
          <defs>
            <marker id="arrow-detail" markerwidth="8" markerheight="8" refx="7" refy="4" orient="auto">
              <path d="M0,0 L8,4 L0,8 Z" class="diagram-arrow"></path>
            </marker>
          </defs>

          <rect class="diagram-boundary" x="25" y="35" width="180" height="48" rx="4"></rect>
          <text x="115" y="65" text-anchor="middle">打开配置明细</text>
          <rect class="diagram-boundary" x="250" y="35" width="180" height="48" rx="4"></rect>
          <text x="340" y="65" text-anchor="middle">点击新增明细</text>
          <rect class="diagram-boundary" x="475" y="35" width="220" height="48" rx="4"></rect>
          <text x="585" y="65" text-anchor="middle">选择范围类型及对象</text>
          <rect class="diagram-boundary" x="740" y="35" width="250" height="48" rx="4"></rect>
          <text x="865" y="65" text-anchor="middle">POST /checkDetail</text>

          <path class="diagram-call" d="M205 59 H242" marker-end="url(#arrow-detail)"></path>
          <path class="diagram-call" d="M430 59 H467" marker-end="url(#arrow-detail)"></path>
          <path class="diagram-call" d="M695 59 H732" marker-end="url(#arrow-detail)"></path>
          <path class="diagram-call" d="M865 83 V135" marker-end="url(#arrow-detail)"></path>

          <rect class="diagram-note" x="740" y="135" width="250" height="58" rx="4"></rect>
          <text x="865" y="160" text-anchor="middle">返回 warnings</text>
          <text x="865" y="181" text-anchor="middle">是否为空？</text>

          <path class="diagram-call" d="M740 164 H620 V215" marker-end="url(#arrow-detail)"></path>
          <text class="diagram-label" x="682" y="154" text-anchor="middle">非空</text>
          <path class="diagram-call" d="M990 164 H1025 V215" marker-end="url(#arrow-detail)"></path>
          <text class="diagram-label" x="1008" y="154" text-anchor="middle">为空或检查异常</text>

          <rect class="diagram-boundary" x="500" y="215" width="240" height="58" rx="4"></rect>
          <text x="620" y="239" text-anchor="middle">提示可能存在重复/覆盖</text>
          <text x="620" y="260" text-anchor="middle">提供“取消 / 继续保存”</text>
          <rect class="diagram-boundary" x="915" y="215" width="170" height="58" rx="4"></rect>
          <text x="1000" y="239" text-anchor="middle">直接尝试保存</text>
          <text x="1000" y="260" text-anchor="middle">原保存流程不阻断</text>

          <path class="diagram-call" d="M560 273 V320" marker-end="url(#arrow-detail)"></path>
          <text class="diagram-label" x="535" y="302" text-anchor="middle">取消</text>
          <path class="diagram-call" d="M690 273 V320" marker-end="url(#arrow-detail)"></path>
          <text class="diagram-label" x="718" y="302" text-anchor="middle">继续保存</text>
          <path class="diagram-call" d="M1000 273 V320" marker-end="url(#arrow-detail)"></path>

          <rect class="diagram-boundary" x="430" y="320" width="230" height="48" rx="4"></rect>
          <text x="545" y="350" text-anchor="middle">取消：不调用 addDetail</text>
          <rect class="diagram-boundary" x="690" y="320" width="180" height="48" rx="4"></rect>
          <text x="780" y="350" text-anchor="middle">继续保存</text>
          <rect class="diagram-boundary" x="915" y="320" width="170" height="48" rx="4"></rect>
          <text x="1000" y="350" text-anchor="middle">POST /addDetail</text>

          <path class="diagram-call" d="M870 344 H907" marker-end="url(#arrow-detail)"></path>
          <path class="diagram-call" d="M1000 368 V420" marker-end="url(#arrow-detail)"></path>

          <rect class="diagram-note" x="850" y="420" width="225" height="52" rx="4"></rect>
          <text x="962" y="451" text-anchor="middle">保存成功后刷新明细</text>
        </svg>
</div>

1. 用户打开配置明细，点击“新增明细”，选择范围类型及层级对象。
2. 页面先调用`/checkDetail`，只读取当前配置已有明细并返回提示，不写数据库。
3. `warnings`为空时直接调用`/addDetail`；非空时展示取消和继续保存，不强制阻止保存。
4. 用户取消时不保存；用户继续时调用`/addDetail`。
5. 检查接口异常时提示“重复范围检查未完成，将直接尝试保存”，随后仍执行原新增流程。
6. 保存成功后关闭新增弹窗并重新加载明细；保存失败时保留当前弹窗，避免用户重复录入。

## 3 重复范围提示与删除校验

### 3.1 重复范围判定

检查基于当前查询配置内已有明细与本次待新增明细做范围包含关系判断。检查结果只用于提示，历史重复配置仍允许保留。

| 判定场景 | 判定方式 | 提示性质 |
| --- | --- | --- |
| 同类型同对象 | 范围类型一致且对应ID一致。 | 提示继续保存会产生重复明细。 |
| 租户或服务覆盖下级范围 | 租户/服务对应的租户ID与已有审批类型、业务类型、流程图所属租户一致。 | 提示新增范围已被已有范围覆盖，或新增范围会覆盖已有范围。 |
| 审批类型覆盖下级范围 | 已有或新增审批类型ID与业务类型所属审批类型、流程图所属审批类型一致。 | 提示两级配置覆盖范围相同或存在包含关系。 |
| 业务类型重复 | 要求同一租户，再比较业务类型ID；ID无法对应时比较业务类型名称。 | 跨租户同名业务类型不提示。 |
| 流程图重复 | 比较流程图ID；不跨租户推断流程图同名覆盖。 | 同一流程图重复或被上级范围覆盖时提示。 |

服务范围在查询口径上等价于服务对应租户范围，因此服务与同租户下的审批类型、业务类型、流程图之间也可能触发覆盖提示。

### 3.2 非阻断提示规则

| 条件 | 页面行为 | 结果 |
| --- | --- | --- |
| `warnings`为空 | 不展示确认框。 | 直接保存。 |
| `warnings`非空 | 标题“检测到可能重复的查询范围”，展示全部提示，按钮“取消 / 继续保存”。 | 取消不保存；继续保存仍写入明细。 |
| `/checkDetail`请求异常 | 提示检查未完成，不展示阻断框。 | 继续尝试原保存流程。 |
| 检查与保存之间配置被并发修改 | 提示结果可能已经过期。 | 以保存时的业务校验和数据库结果为准。 |

### 3.3 明细删除归属校验

删除明细请求必须同时携带`queryConfigId`和`queryConfigDetailId`。后端先确认查询配置存在，再按明细ID与查询配置ID联合条件删除。

| 场景 | 处理 | 页面结果 |
| --- | --- | --- |
| 配置存在且明细属于该配置 | 删除影响行数为 1。 | 提示删除成功并刷新明细。 |
| 配置不存在 | 返回查询配置不存在。 | 不删除任何明细。 |
| 明细不存在或不属于该配置 | 联合条件删除影响行数为 0，记录告警。 | 提示“明细不存在或不属于当前查询配置，请刷新后重试”。 |
| 旧调用方只传明细ID | 入口必填校验失败。 | 返回 HTTP 400。 |

## 4 指定主键与数据一致性

多环境数据同步时，数据库自增可能产生不同主键。新增租户和审批类型允许人工指定ID，以保证关联配置在多环境中的ID一致。

### 4.1 租户ID

| 输入情况 | 校验与处理 | SQL/数据库行为 | 页面展示 |
| --- | --- | --- | --- |
| 未填写 | 请求字段省略或为`null`。 | 插入 SQL 不包含`id`列，使用`t_tenant`自增。 | 列表和详情展示数据库生成ID。 |
| 填写正整数 | 入口使用`@Min(1)`校验；Service 先按ID查询，已存在时返回租户已存在。 | 插入 SQL 显式包含`id`。 | 列表展示租户ID；编辑弹窗只读展示。 |
| 填写 0、负数或非整数 | 请求入口校验失败。 | 不执行插入。 | 提示租户ID必须为正整数。 |
| 并发提交相同ID | 预检查可能同时通过。 | 由数据库主键唯一约束最终兜底，后提交请求失败。 | 新增失败，不产生重复主键。 |

### 4.2 审批类型ID

| 输入情况 | 校验与处理 | SQL/数据库行为 | 页面展示 |
| --- | --- | --- | --- |
| 未填写 | 请求字段省略或为`null`。 | 插入 SQL 不包含`id`列，使用`t_type`自增。 | 列表和详情展示数据库生成ID。 |
| 填写正整数 | 入口使用`@Min(1)`校验；Service 在现有租户级维护锁内检查ID是否已存在，并继续校验同租户审批类型名称。 | 插入 SQL 显式包含`id`。 | 列表展示审批类型ID；详情展示审批类型ID。 |
| 填写 0、负数或非整数 | 请求入口校验失败。 | 不执行插入。 | 提示审批类型ID必须为正整数。 |
| 并发提交相同ID | 预检查可能同时通过。 | 由数据库主键唯一约束最终兜底，后提交请求失败。 | 新增失败，不产生重复主键。 |

### 4.3 数据库变更说明

- 本需求无 DDL、DML、索引或表结构变更，无需执行上线 SQL。
- 指定ID复用主键索引；Service 的存在性检查用于友好提示，最终一致性由数据库主键约束保证。
- 显式插入较大主键后，MySQL 可能将后续自增起点推进到该值之后，这是自增机制的既有行为，不是本次新增的触发器或序列。
- 若后续人工通过页面创建了数据，回退代码不会自动删除这些数据；需要按业务单独确认和备份后处理。

## 5 接口变更（简版）

管理端请求统一经过开发环境网关前缀`/api/jupiter-carpo-server/pt`；后端 Controller 映射以各接口说明中的后端路径为准。公共响应包装`code`、`message`不重复展开。

### 5.1 查询配置接口

#### 5.1.1 查询配置分页列表

现有接口接入`POST /api/jupiter-carpo-server/pt/query/config/pageList`

用途：分页查询配置列表，供“查询配置”页面首次加载、筛选和翻页使用。后端映射：`/query/config/pageList`。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `page` | body | PageModel | 是 | `currentPage`为 1～200，`pageSize`为 1～100。 |
| `queryConfigCode` | body | String | 否 | 配置代码筛选，最长 64。 |
| `queryConfigName` | body | String | 否 | 配置名称筛选，最长 128。 |

**关键出参**

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `totalCount` | Long | 总记录数。 |
| `queryConfigList` | List<Item> | 当前页配置列表。 |
| `id` | Integer | 配置ID。 |
| `queryConfigCode` | String | 配置代码。 |
| `queryConfigName` | String | 配置名称。 |
| `queryConfigDesc` | String | 配置描述。 |

**请求样例**

```json
{
  "page": {
    "currentPage": 1,
    "pageSize": 20
  },
  "queryConfigCode": "QUERY_CONFIG_DEMO",
  "queryConfigName": "示例"
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "totalCount": 1,
    "queryConfigList": [
      {
        "id": 1,
        "queryConfigCode": "QUERY_CONFIG_DEMO",
        "queryConfigName": "示例查询配置",
        "queryConfigDesc": "查询配置管理示例",
        "createTime": "2026-11-25 16:00:00",
        "updateTime": "2026-11-25 16:00:00"
      }
    ]
  }
}
```

#### 5.1.2 新增查询配置

现有接口接入`POST /api/jupiter-carpo-server/pt/query/config/add`

用途：新增一条查询配置。后端映射：`/query/config/add`。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `queryConfigCode` | body | String | 是 | 配置代码，1～64 字符；后端去空格并校验重复。 |
| `queryConfigName` | body | String | 是 | 配置名称，1～128 字符；后端去空格并校验重复。 |
| `queryConfigDesc` | body | String | 否 | 配置描述，最长 500 字符。 |

**关键出参**：无业务字段，使用通用`BaseRsp`返回处理结果。

**请求样例**

```json
{
  "queryConfigCode": "QUERY_CONFIG_DEMO",
  "queryConfigName": "示例查询配置",
  "queryConfigDesc": "查询配置管理示例"
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success"
}
```

#### 5.1.3 修改查询配置

现有接口接入`POST /api/jupiter-carpo-server/pt/query/config/update`

用途：修改配置名称和描述。配置代码新增后不可修改。后端映射：`/query/config/update`。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `id` | body | Integer | 是 | 查询配置ID。 |
| `queryConfigName` | body | String | 是 | 配置名称，1～128 字符；排除自身后校验重复。 |
| `queryConfigDesc` | body | String | 否 | 配置描述，最长 500 字符。 |

**关键出参**：无业务字段，使用通用`BaseRsp`返回处理结果。

**请求样例**

```json
{
  "id": 1,
  "queryConfigName": "示例查询配置-已修改",
  "queryConfigDesc": "修改后的查询配置说明"
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success"
}
```

#### 5.1.4 删除查询配置

现有接口接入`POST /api/jupiter-carpo-server/pt/query/config/delete`

用途：删除一条配置及其全部明细。后端映射：`/query/config/delete`。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `queryConfigId` | body | Integer | 是 | 待删除的查询配置ID。 |

**关键出参**：无业务字段，使用通用`BaseRsp`返回处理结果。

**请求样例**

```json
{
  "queryConfigId": 1
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success"
}
```

#### 5.1.5 查询配置详情

现有接口接入`POST /api/jupiter-carpo-server/pt/query/config/detail`

用途：返回配置基本信息及明细列表，并回填租户、服务、审批类型、业务类型、流程图名称。后端映射：`/query/config/detail`。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `id` | body | Integer | 是 | 查询配置ID。 |

**关键出参**

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | Integer | 配置ID。 |
| `queryConfigCode` | String | 配置代码。 |
| `queryConfigName` | String | 配置名称。 |
| `queryConfigDesc` | String | 配置描述。 |
| `queryConfigDetailList` | List<Item> | 配置明细列表。 |
| `detailId` | Integer | 明细ID。 |
| `queryConfigDetailType` | String | 范围类型代码。 |
| `queryConfigDetailTypeName` | String | 范围类型名称。 |
| `tenantId`/`tenantName` | Integer/String | 租户ID与名称。 |
| `serviceId`/`serviceName` | Integer/String | 服务ID与名称。 |
| `flowTypeId`/`flowTypeName` | Integer/String | 审批类型ID与名称。 |
| `busTypeId`/`busTypeName` | Integer/String | 业务类型ID与名称。 |
| `workflowId`/`workflowName` | Integer/String | 流程图ID与名称。 |
| `workflowPk` | String | 流程图代码，兼容旧数据回显。 |
| `createTime` | Date | 明细创建时间。 |

**请求样例**

```json
{
  "id": 1
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "id": 1,
    "queryConfigCode": "QUERY_CONFIG_DEMO",
    "queryConfigName": "示例查询配置",
    "queryConfigDesc": "查询配置管理示例",
    "queryConfigDetailList": [
      {
        "detailId": 10,
        "queryConfigDetailType": "t_type.id",
        "queryConfigDetailTypeName": "审批类型",
        "tenantId": 1001,
        "tenantName": "示例租户",
        "flowTypeId": 2001,
        "flowTypeName": "示例审批类型",
        "createTime": "2026-11-25 16:10:00"
      }
    ],
    "createTime": "2026-11-25 16:00:00",
    "updateTime": "2026-11-25 16:10:00"
  }
}
```

#### 5.1.6 新增查询配置明细

现有接口接入`POST /api/jupiter-carpo-server/pt/query/config/addDetail`

用途：新增租户、服务、审批类型、业务类型或流程图范围。后端映射：`/query/config/addDetail`。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `queryConfigId` | body | Integer | 是 | 所属查询配置ID。 |
| `queryConfigDetailType` | body | String | 是 | 范围类型代码：`t_tenant.id`、`service_id`、`t_type.id`、`t_type_detail.id`、`workflow.id`。 |
| `tenantId` | body | Integer | 条件必填 | 租户范围时必填；传入时必须大于等于 1。 |
| `serviceId` | body | Integer | 条件必填 | 服务范围时必填；传入时必须大于等于 1。 |
| `flowTypeId` | body | Integer | 条件必填 | 审批类型范围时必填；传入时必须大于等于 1。 |
| `busTypeId` | body | Integer | 条件必填 | 业务类型范围时必填；传入时必须大于等于 1。 |
| `workflowId` | body | Integer | 条件必填 | 流程图范围的优先入参；传入时必须大于等于 1。 |
| `workflowPk` | body | String | 否 | 兼容旧调用方的流程图代码；未传`workflowId`时使用。 |

**关键出参**：无业务字段，使用通用`BaseRsp`返回保存结果。

**请求样例**

```json
{
  "queryConfigId": 1,
  "queryConfigDetailType": "t_type.id",
  "flowTypeId": 2001
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success"
}
```

#### 5.1.7 检查明细重复范围

新增接口`POST /api/jupiter-carpo-server/pt/query/config/checkDetail`

用途：只读检查待新增明细与当前配置已有明细是否存在重复或覆盖关系，返回非阻断提示。后端映射：`/query/config/checkDetail`。

**关键入参**：与 5.1.6 `/addDetail` 相同，范围字段按`queryConfigDetailType`选择。

**关键出参**

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `warnings` | List<String> | 可能重复或覆盖的提示；为空表示未发现提示。 |

**请求样例**

```json
{
  "queryConfigId": 1,
  "queryConfigDetailType": "t_type.id",
  "flowTypeId": 2001
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "warnings": [
      "新增审批类型[示例审批类型]已被已有租户[示例租户]覆盖，继续保存可能产生重复配置。"
    ]
  }
}
```

#### 5.1.8 查询已发布流程图列表

新增接口`POST /api/jupiter-carpo-server/pt/query/config/workflowList`

用途：按租户查询状态为已发布（`status = 1`）的流程图，供新增明细下拉选择。后端映射：`/query/config/workflowList`。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `tenantId` | body | Integer | 否 | 流程图所属租户ID；不传时返回全部已发布流程图。 |

**关键出参**

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `workFlowModels` | List<ConfigWorkFlowModel> | 流程图列表。 |
| `workflowId` | Integer | 流程图ID。 |
| `workflowName` | String | 流程图名称。 |
| `tenantId` | Integer | 流程图所属租户ID。 |
| `status` | Integer | 状态，当前返回已发布流程图。 |

**请求样例**

```json
{
  "tenantId": 1001
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success",
  "data": {
    "workFlowModels": [
      {
        "workflowId": 3001,
        "workflowName": "示例流程图",
        "tenantId": 1001,
        "status": 1
      }
    ]
  }
}
```

#### 5.1.9 删除查询配置明细

修改接口`POST /api/jupiter-carpo-server/pt/query/config/deleteDetail`

用途：按查询配置ID和明细ID联合删除单条明细，避免误删其它配置的明细。后端映射：`/query/config/deleteDetail`。

**具体变更与兼容性**：请求新增必填字段`queryConfigId`。旧调用方只传`queryConfigDetailId`时入口校验返回 HTTP 400；同时传错配置ID和明细ID时不会删除记录，并提示刷新重试。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `queryConfigId` | body | Integer | 是 | 明细所属查询配置ID，新增必填。 |
| `queryConfigDetailId` | body | Integer | 是 | 待删除明细ID。 |

**关键出参**：无业务字段，使用通用`BaseRsp`返回删除结果。

**请求样例**

```json
{
  "queryConfigId": 1,
  "queryConfigDetailId": 10
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success"
}
```

### 5.2 租户与审批类型接口

#### 5.2.1 新增租户

修改接口`POST /api/jupiter-carpo-server/pt/tenant/addTenant`

用途：新增租户，可选择显式传入租户ID。后端映射：`/tenant/addTenant`。

**具体变更与兼容性**：新增可选字段`tenantId`。不传时保持原自增行为；传入正整数时按该ID插入。其他原有字段不变。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `serviceId` | body | Integer | 是 | 服务ID。 |
| `tenantId` | body | Integer | 否 | 新增可选租户主键，必须为正整数；已存在时新增失败。 |
| `tenantName` | body | String | 是 | 租户名称，最长 50 字符。 |
| `openPush` | body | Integer | 是 | 开启极光，1 为是，2 为否。 |
| `linkUrl` | body | String | 否 | 跳转地址。 |
| `pushTo` | body | String | 否 | 接收方服务ID，逗号分隔，最长 256。 |
| `skipUrl` | body | String | 否 | 极光跳转地址，最长 512。 |

**关键出参**：无业务字段，使用通用`BaseRsp`返回新增结果。

**请求样例**

```json
{
  "serviceId": 9001,
  "tenantId": 1001,
  "tenantName": "示例租户",
  "openPush": 2,
  "linkUrl": "",
  "pushTo": "",
  "skipUrl": ""
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success"
}
```

#### 5.2.2 新增审批类型

修改接口`POST /api/jupiter-carpo-server/pt/type/addType`

用途：新增审批类型，可选择显式传入审批类型ID。后端映射：`/type/addType`。

**具体变更与兼容性**：新增可选字段`id`。不传时保持原自增行为；传入正整数时按该ID插入。原租户归属和同租户审批类型名称重复校验保持不变。

**关键入参**

| 字段 | 位置 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- | --- |
| `id` | body | Integer | 否 | 新增可选审批类型主键，必须为正整数；已存在时新增失败。 |
| `tenantId` | body | Integer | 是 | 所属租户ID。 |
| `flowType` | body | String | 是 | 审批类型名称，最长 100 字符。 |

**关键出参**：无业务字段，使用通用`BaseRsp`返回新增结果。

**请求样例**

```json
{
  "id": 2001,
  "tenantId": 1001,
  "flowType": "示例审批类型"
}
```

**响应样例**

```json
{
  "code": 200,
  "message": "success"
}
```

## 6 兼容、运行风险与上线要求

### 6.1 兼容性

| 变更项 | 兼容策略 | 旧调用方影响 |
| --- | --- | --- |
| 查询配置分页、新增、修改、删除、详情、新增明细 | URL、请求字段和原业务语义保持不变，本次由新页面接入。 | 无协议影响。 |
| 查询配置详情响应 | 新增`serviceName`、`workflowName`等展示字段。 | 仅增加响应字段，按原字段读取的调用方不受影响。 |
| 新增明细请求 | 新增可选`workflowId`，保留`workflowPk`。 | 旧调用方继续使用流程图代码方式。 |
| 删除明细请求 | `queryConfigId`新增为必填。 | 只传明细ID的旧调用方返回 HTTP 400，必须升级。 |
| 租户新增、审批类型新增 | 新增可选ID字段，未填写时走自增。 | 旧请求不传新增字段时保持原行为。 |
| 前端查询配置 URL | 统一补齐`/pt`网关前缀。 | 仅修正开发环境请求路径；其他环境需核验网关前缀是否一致。 |

### 6.2 权限边界

当前查询配置没有已确认的资源归属权限模型。Controller、Service、WebFilter、Auth 代理及现有权限组件中未找到可复用的查询配置管理权限入口，网关权限规则也不在当前代码范围内。

- 将查询配置路由放在基础路由后，前端菜单可见不代表后端操作权限已经闭环。
- 明细删除已通过“查询配置ID + 明细ID”限制删除范围，但调用方若同时篡改两个ID，仍需要网关或操作权限拦截。
- 上线前必须核对网关是否对`/query/config/**`配置查看、新增、修改、删除权限，并区分查看与维护操作。
- 不能把联合删除条件视为完整鉴权，也不能仅依赖前端路由隐藏菜单。

### 6.3 运行风险

| 风险 | 影响 | 当前处理 | 上线关注点 |
| --- | --- | --- | --- |
| 流程图提交未校验发布状态和租户归属 | `/workflowList`只返回已发布流程图，但直接调用`/addDetail`时按ID查询，未确认状态和租户。 | 候选列表做前端过滤；后端保存沿用原流程图查找逻辑。 | 补充后端`status = 1`和租户条件校验。 |
| 检查与保存存在并发窗口 | `/checkDetail`与`/addDetail`是两次请求，提示可能过期；相同明细可被重复写入。 | 检查结果作为非阻断提示，不引入事务锁或唯一约束。 | 如需严格幂等，应对完全相同明细增加后端幂等或数据库唯一约束，并先清理历史重复数据。 |
| 显式大主键影响自增起点 | 后续数据库自增ID可能跳变。 | 属于 MySQL 自增机制既有行为。 | 跨环境复制数据时统一规划ID段，避免人工占用未来主键。 |
| 流程图列表无分页 | 租户流程图较多时，接口响应和下拉选项数量持续增长。 | 当前一次返回该租户全部已发布流程图。 | 流程量较大时改为服务端分页或远程搜索。 |
| 审批类型下拉单页上限 | 某租户审批类型超过100条时，页面只展示第一页。 | 请求固定`pageSize: 100`，满足现有分页入口上限。 | 如业务存在超过100条审批类型的租户，需要增加滚动分页或远程搜索。 |
| 关联对象被删除 | 明细仍保留原ID，但页面无法回填名称。 | 展示“信息已失效”，不回退展示裸ID。 | 需要时才评估历史数据清理，不自动删除配置。 |
| 主键冲突并发 | 预检查通过后，另一请求可能先插入相同ID。 | 数据库主键约束最终兜底，新增失败。 | 用户需更换ID或使用自增；确认失败提示可读。 |

### 6.4 上线与回退

- 建议先发布携带`queryConfigId`的前端，再发布要求`queryConfigId`的后端；旧后端会忽略新增请求字段，可避免新后端先上线导致旧页面删除失败。
- 上线后重点观察`/query/config/**`的 400、404、500 比例，查询配置详情耗时，流程图列表响应体大小，以及新增租户/审批类型的主键冲突错误。
- 回退时成对回退查询配置前端和后端改动；删除明细接口的回滚必须同时恢复旧前端和旧后端，避免只回退一侧造成协议不匹配。
- 无数据库回滚 SQL。代码回退不会自动撤销已通过页面写入的配置或显式ID数据，必要时按业务备份后人工处理。

## 7 自测用例

| 用例编号 | 场景/类型 | 前置条件 | 操作步骤 | 预期结果 |
| --- | --- | --- | --- | --- |
| TC-01 | 查询配置列表-正常 | 存在多条查询配置。 | 按配置代码、配置名称分别筛选并翻页。 | 列表返回匹配数据，总数和分页正确；超过100的页大小被拒绝。 |
| TC-02 | 查询配置新增-正常 | 代码和名称均未被占用。 | 填写代码、名称、描述后保存。 | 新增成功，列表出现新记录。 |
| TC-03 | 查询配置新增-重复 | 已存在相同代码或名称。 | 提交重复代码或重复名称。 | 保存失败并返回已存在提示，不新增记录。 |
| TC-04 | 查询配置编辑-正常 | 查询配置已存在。 | 修改名称和描述，尝试修改代码。 | 名称和描述更新成功，代码不可修改。 |
| TC-05 | 查询配置删除-正常 | 配置存在且包含明细。 | 确认删除配置。 | 配置及其全部明细删除，列表刷新。 |
| TC-06 | 明细展示-正常 | 明细关联对象均存在。 | 打开配置明细。 | 展示范围类型、对象名称、创建时间，不展示裸ID。 |
| TC-07 | 明细展示-历史失效 | 明细关联对象已删除。 | 打开配置明细。 | 对应范围对象显示“信息已失效”，页面不回退展示裸ID。 |
| TC-08 | 租户新增-未填ID | 新增租户表单未填写租户ID。 | 填写其它必填字段后保存。 | 数据库按自增生成租户ID，列表和详情可看到该ID。 |
| TC-09 | 租户新增-指定ID | 目标租户ID未被占用。 | 填写合法正整数租户ID并保存。 | 按填写的ID新增成功，列表和详情展示该ID。 |
| TC-10 | 租户新增-异常ID | 分别准备 0、负数、已存在ID。 | 提交对应租户ID。 | 非正整数被入口校验拒绝；重复ID返回已存在，不新增记录。 |
| TC-11 | 审批类型新增-未填ID | 新增审批类型表单未填写ID。 | 选择租户、填写名称后保存。 | 数据库按自增生成审批类型ID，列表和详情展示该ID。 |
| TC-12 | 审批类型新增-指定ID | 目标审批类型ID未被占用。 | 填写合法正整数ID并保存。 | 按填写的ID新增成功，列表和详情展示该ID。 |
| TC-13 | 审批类型新增-异常ID | 分别准备 0、负数、已存在ID。 | 提交对应审批类型ID。 | 非正整数被入口校验拒绝；重复ID返回已存在，不新增记录。 |
| TC-14 | 新增明细-联动 | 存在租户、审批类型、业务类型和已发布流程图。 | 依次切换租户、审批类型、业务类型、流程图范围。 | 下级选择被清空并按层级重新加载，提交字段与范围类型匹配。 |
| TC-15 | 审批类型加载-边界 | 所选租户存在审批类型。 | 选择租户触发审批类型列表请求。 | 请求使用`pageSize: 100`，不出现“需要在1和100之间”。 |
| TC-16 | 重复范围-取消 | 新增范围与已有范围重复或覆盖。 | `/checkDetail`返回`warnings`后点击取消。 | 不调用`/addDetail`，明细数量不变。 |
| TC-17 | 重复范围-继续 | 新增范围与已有范围重复或覆盖。 | `/checkDetail`返回`warnings`后点击继续保存。 | 调用`/addDetail`并保存成功，明细刷新后出现新记录。 |
| TC-18 | 重复检查-异常兜底 | `/checkDetail`不可用或返回异常。 | 点击保存新增明细。 | 提示检查未完成，仍继续尝试原保存流程，不被辅助检查阻断。 |
| TC-19 | 明细删除-正常 | 明细属于当前查询配置。 | 携带正确的`queryConfigId`和明细ID删除。 | 影响行数为1，删除成功并刷新明细。 |
| TC-20 | 明细删除-越界 | 明细属于其它查询配置。 | 携带错误配置ID和该明细ID删除。 | 不删除记录，提示“明细不存在或不属于当前查询配置，请刷新后重试”。 |
| TC-21 | 旧调用方兼容 | 请求只传明细ID。 | 调用`/deleteDetail`。 | 入口校验失败并返回HTTP 400，不执行删除。 |
| TC-22 | 流程图列表-数据范围 | 存在已发布、未发布及不同租户流程图。 | 按目标租户调用`/workflowList`。 | 只返回目标租户状态为已发布的流程图。 |
