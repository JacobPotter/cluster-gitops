hs = {}
if obj.status ~= nil then
  if obj.status.secretMAC ~= nil and obj.status.secretMAC ~= "" then
    hs.status = "Healthy"
    hs.message = "Dynamic secret synced successfully"
    return hs
  elseif obj.status.error ~= nil and obj.status.error ~= "" then
    hs.status = "Degraded"
    hs.message = obj.status.error
    return hs
  end
end
hs.status = "Progressing"
hs.message = "Waiting for dynamic secret synchronization"
return hs
