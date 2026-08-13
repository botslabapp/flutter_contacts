# contacts_service HarmonyOS 适配（`staging_agp_8.2.2_sdk35_ohos`）

在 **不修改 Android / iOS / Dart API** 的前提下，为 `contacts_service` 0.6.5 增加鸿蒙平台实现。

宿主工程继续使用：

```dart
ContactsService.openDeviceContactPicker();
contact.phones?.first.value;
```

## 权限

系统联系人 Picker 走 `contact.selectContacts()`，由用户勾选授权，**不需要**在应用 `module.json5` 中声明 `READ_CONTACTS`。

`getContacts()` 走 `queryContacts()`，需要 `READ_CONTACTS`（system_basic）。无该权限时鸿蒙实现返回空列表，避免崩溃。

## 使用

```yaml
contacts_service:
  git:
    url: git@github.com:botslabapp/flutter_contacts.git
    ref: staging_agp_8.2.2_sdk35_ohos
```
