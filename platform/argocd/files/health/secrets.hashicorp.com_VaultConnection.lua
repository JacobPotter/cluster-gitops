hs = {}
if obj.status ~= nil then
  if obj.status.valid == true then
    hs.status = "Healthy"
    hs.message = "VaultConnection is valid"
    return hs
  elseif obj.status.valid == false or (obj.status.error ~= nil and obj.status.error ~= "") then
    hs.status = "Degraded"
    hs.message = obj.status.error or "VaultConnection is invalid"
    return hs
  end
  if obj.status.conditions ~= nil then
    for _, condition in ipairs(obj.status.conditions) do
      if condition.type == "Accepted" and condition.status == "True" then
        hs.status = "Healthy"
        hs.message = condition.message or "VaultConnection is accepted"
        return hs
      elseif condition.type == "Accepted" and condition.status == "False" then
        hs.status = "Degraded"
        hs.message = condition.message or "VaultConnection rejected"
        return hs
      end
    end
  end
end
hs.status = "Progressing"
hs.message = "Waiting for connection status"
return hs
