  bool CheckSerialAccessPermission(const url::Origin& embedding_origin) const;

  bool CheckPermission(blink::PermissionType permission,
                       base::Value::Dict details) const;
