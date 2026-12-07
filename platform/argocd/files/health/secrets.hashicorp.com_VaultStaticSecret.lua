hs = {}
if obj.status ~= nil then
  if obj.status.secretMAC ~= nil and obj.status.secretMAC ~= "" then
    hs.status = "Healthy"
    hs.message = "Secret synced successfully"
    return hs
  elseif obj.status.error ~= nil and obj.status.error ~= "" then
    hs.status = "Degraded"
    hs.message = obj.status.error
    return hs
  end
  if obj.status.conditions ~= nil then
    for _, condition in ipairs(obj.status.conditions) do
      if condition.type == "SecretSynced" and condition.status == "True" then
        hs.status = "Healthy"
        hs.message = condition.message or "Secret synced successfully"
        return hs
      elseif condition.type == "SecretSyncError" and condition.status == "True" then
        hs.status = "Degraded"
        hs.message = condition.message or "Secret synchronization error"
        return hs
      end
    end
  end
end
hs.status = "Progressing"
hs.message = "Waiting for secret synchronization"
return hs
