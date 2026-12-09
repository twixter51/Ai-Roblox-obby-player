local HttpService = game:GetService("HttpService")

local resp = HttpService:PostAsync(
    "http://127.0.0.1:8000/action",
    HttpService:JSONEncode({
        distance_to_edge = 2,
        grounded = true,
    }),
    Enum.HttpContentType.ApplicationJson
)

local policyResponse = HttpService:PostAsync(
    "http://127.0.0.1:8000/policy",
    HttpService:JSONEncode({
        distance_to_edge = 8,
        height = 0,
        horizontal_speed = 0,
        vertical_speed = 0,
        grounded = true,
        gap_width = 5,
    }),
    Enum.HttpContentType.ApplicationJson
)

print("Jump rule:", HttpService:JSONDecode(resp).action)
print("PPO:", HttpService:JSONDecode(policyResponse).action)
