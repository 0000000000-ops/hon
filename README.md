# XHSKit V6 · 快捷拉黑（原生 onebox 精准定位 + 文档导入）

## 这一版解决的两个问题

1. **「明明搜得出来，插件却失败」** —— 以前用模糊用户搜索，前几条全是相似号，插件不敢猜就直接判失败。
   V6 改成直接调小红书搜索页用的那条接口，取响应里的 data.onebox（model_type = onebox_user），
   它对应的就是原生搜索页顶部那张**用户卡**，也就是你截图里「直接搜索就能精准定位」的那个账号。
2. **批量导入** —— 面板新增「导入」按钮，可选 txt/csv，一行一个号；也支持把文件丢进
   <App沙盒>/Documents/XHSKit/import/，打开面板自动并入输入框（处理过的文件移到 import/done/）。

## 解析与拉黑的完整链路（全部底层，无任何页面跳转）

| 步骤 | 调用 | 说明 |
|---|---|---|
| 1 | SearchApiService.notesWithQueryItems: | 传 NSDictionary（keyword/page/page_size/search_id/source/scene…）；传 NSArray 会 unrecognized selector |
| 2 | WSRURL -xypm_data | 拿到 WorldSnakeDataRequest |
| 3 | -rac_signalForJSONResponse | 必须走 RAC；responseJson:completion: 是 Swift 闭包，OC 直调会 SIGSEGV |
| 4 | 读 data.onebox.onebox_user.id | 就是目标 userId（24 位 hex） |
| 5 | XYPMMessageNetworkManager -blockUserWithUserId: | 落地 POST /api/sns/v1/user/block（body 仅 user_id=） |
| 6 | XYUserAPIService -myUserBlackListStartWithLastUserId:pageSize: | 整批只拉一次黑名单，逐条确认 |

兜底：onebox 没给用户时，回退 searchUser:page:rows:（page 必须从 1 开始）→
userInfoWithId: 取 red_id 做精确比对，最多翻 2 页 / 验 24 个候选。

## 实测证据（设备 events.jsonl，2026-11-09）

    {"step":"onebox-hit","keyword":"yyy866","type":"onebox_user",
     "userId":"657ef18a000000002002d561","title":"疯狂小杨弟「三只羊」"}
    {"step":"item","account":"yyy866","ok":true,"detail":"已拉黑","userId":"657ef18a000000002002d561"}
    {"step":"onebox-hit","keyword":"1102711160","type":"onebox_user",
     "userId":"5feaa9f30000000001007355","title":"肝乙鼠"}
    {"step":"item","account":"1102711160","ok":true,"detail":"已拉黑","userId":"5feaa9f30000000001007355"}
    {"step":"verified","account":"yyy866","verified":true}
    {"step":"verified","account":"1102711160","verified":true}
    {"step":"batch-done","ok":2,"verified":2,"fail":0}

yyy866 的 onebox 描述为「笔记·3306 | 粉丝·3.4万」，与客户端搜索页展示一致。

## 抓包依据

- POST https://www.xiaohongshu.com/api/sns/v1/user/block ，body 只有 user_id=<24位hex>，
  返回 {"result":0,"success":true,"msg":""}。
- GET /api/sns/v10/search/notes?keyword=... 响应里 data.onebox.model_type = onebox_user，
  onebox_user.id 即目标账号，mix_track_id 末尾带上用户输入的号。

## 面板

- 「快捷拉黑」半屏，可上拉全屏；输入框加大（196pt）。
- 按钮：开始拉黑 / 导入 / 诊断 / 停止。
- 进度：… 处理中、✓ 已拉黑且黑名单确认、⚠ 已下发未确认、✗ 失败（附原因）。

## 安装

    cp XHSKit.dylib /var/mobile/Documents/XHSKit/XHSKit.dylib
    /var/jb/usr/bin/ldid -S /var/mobile/Documents/XHSKit/XHSKit.dylib
    cp /var/mobile/Documents/XHSKit/XHSKit.dylib \
       /var/containers/Bundle/Application/<APP-UUID>/discover.app/Frameworks/XHSKit.dylib
    chown mobile:mobile .../Frameworks/XHSKit.dylib
    chmod 755 .../Frameworks/XHSKit.dylib
    killall -9 discover && uiopen -b com.xingin.discover

> **必须先 ldid -S 再拷进 Frameworks**：未签名 dylib 在 iOS 16 会按页校验失败，
> 表现为 App 能启动但插件不生效（不崩、也无日志）。

日志：<App容器>/Documents/XHSKit/events.jsonl

