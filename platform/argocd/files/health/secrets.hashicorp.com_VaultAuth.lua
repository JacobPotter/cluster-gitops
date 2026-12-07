hs = {}
if obj.status ~= nil then
  if obj.status.valid == true then
    hs.status = "Healthy"
    hs.message = "VaultAuth is valid"
    return hs
  elseif obj.status.valid == false or (obj.status.error ~= nil and obj.status.error ~= "") then
    hs.status = "Degraded"
    hs.message = obj.status.error or "VaultAuth validation failed"
    return hs
  end
  if obj.status.conditions ~= nil then
    for _, condition in ipairs(obj.status.conditions) do
      if condition.type == "Valid" and condition.status == "True" then
        hs.status = "Healthy"
        hs.message = condition.message or "VaultAuth is valid"
        return hs
      elseif condition.type == "Valid" and condition.status == "False" then
        hs.status = "Degraded"
        hs.message = condition.message or "VaultAuth validation failed"
        return hs
      end
    end
  end
end
hs.status = "Progressing"
hs.message = "Waiting for auth validation"
return hs
