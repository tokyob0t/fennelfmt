local json = {}
local function decode_error(msg, i)
  return error(("JSON parse error at char " .. i .. ": " .. msg), 0)
end
local function skip_ws(s, i)
  local j = i
  while true do
    local c = string.sub(s, j, j)
    if ((c == " ") or (c == "\n") or (c == "\13") or (c == "\t")) then
      j = (j + 1)
    else
      break
    end
  end
  return j
end
local function parse_string(s, i)
  if (string.sub(s, i, i) ~= "\"") then
    decode_error("expected string", i)
  else
  end
  local j = (i + 1)
  local out = {}
  local done_3f = false
  while ((j <= #s) and not done_3f) do
    local c = string.sub(s, j, j)
    if (c == "\"") then
      done_3f = true
      j = (j + 1)
    elseif (c == "\\") then
      local e = string.sub(s, (j + 1), (j + 1))
      if (e == "\"") then
        table.insert(out, "\"")
        j = (j + 2)
      elseif (e == "\\") then
        table.insert(out, "\\")
        j = (j + 2)
      elseif (e == "/") then
        table.insert(out, "/")
        j = (j + 2)
      elseif (e == "b") then
        table.insert(out, "\8")
        j = (j + 2)
      elseif (e == "f") then
        table.insert(out, "\12")
        j = (j + 2)
      elseif (e == "n") then
        table.insert(out, "\n")
        j = (j + 2)
      elseif (e == "r") then
        table.insert(out, "\13")
        j = (j + 2)
      elseif (e == "t") then
        table.insert(out, "\t")
        j = (j + 2)
      elseif (e == "u") then
        local hex = string.sub(s, (j + 2), (j + 5))
        if not hex:match("^[0-9a-fA-F][0-9a-fA-F][0-9a-fA-F][0-9a-fA-F]$") then
          decode_error("invalid unicode escape", j)
        else
        end
        local code = tonumber(hex, 16)
        if (code < 128) then
          table.insert(out, string.char(code))
        elseif (code < 2048) then
          table.insert(out, string.char((192 + math.floor((code / 64))), (128 + (code % 64))))
        else
          table.insert(out, string.char((224 + math.floor((code / 4096))), (128 + (math.floor((code / 64)) % 64)), (128 + (code % 64))))
        end
        j = (j + 6)
      else
        decode_error("invalid escape", j)
      end
    else
      table.insert(out, c)
      j = (j + 1)
    end
  end
  if not done_3f then
    decode_error("unterminated string", i)
  else
  end
  return table.concat(out), j
end
local function parse_literal(s, i, literal, value)
  if (string.sub(s, i, (i + #literal + -1)) == literal) then
    return value, (i + #literal)
  else
    return decode_error(("expected " .. literal), i)
  end
end
local function parse_number(s, i)
  local j
  if (string.sub(s, i, i) == "-") then
    j = (i + 1)
  else
    j = i
  end
  if (string.sub(s, j, j) == "0") then
    j = (j + 1)
  else
    if not string.match(string.sub(s, j, j), "%d") then
      decode_error("expected number", i)
    else
    end
    while string.match(string.sub(s, j, j), "%d") do
      j = (j + 1)
    end
  end
  if (string.sub(s, j, j) == ".") then
    j = (j + 1)
    if not string.match(string.sub(s, j, j), "%d") then
      decode_error("expected digit after decimal point", j)
    else
    end
    while string.match(string.sub(s, j, j), "%d") do
      j = (j + 1)
    end
  else
  end
  do
    local c = string.sub(s, j, j)
    if ((c == "e") or (c == "E")) then
      j = (j + 1)
      do
        local sign = string.sub(s, j, j)
        if ((sign == "+") or (sign == "-")) then
          j = (j + 1)
        else
        end
      end
      if not string.match(string.sub(s, j, j), "%d") then
        decode_error("expected exponent digit", j)
      else
      end
      while string.match(string.sub(s, j, j), "%d") do
        j = (j + 1)
      end
    else
    end
  end
  local num = tonumber(string.sub(s, i, (j - 1)))
  if (nil == num) then
    decode_error("invalid number", i)
  else
  end
  return num, j
end
local parse_value = nil
local function parse_array(s, i)
  local j = skip_ws(s, (i + 1))
  local arr = {}
  if (string.sub(s, j, j) == "]") then
    return arr, (j + 1)
  else
    local done_3f = false
    while not done_3f do
      local val, next_j = parse_value(s, j)
      table.insert(arr, val)
      j = skip_ws(s, next_j)
      local c = string.sub(s, j, j)
      if (c == ",") then
        j = skip_ws(s, (j + 1))
      elseif (c == "]") then
        done_3f = true
        j = (j + 1)
      else
        decode_error("expected ',' or ']'", j)
      end
    end
    return arr, j
  end
end
local function parse_object(s, i)
  local j = skip_ws(s, (i + 1))
  local obj = {}
  if (string.sub(s, j, j) == "}") then
    return obj, (j + 1)
  else
    local done_3f = false
    while not done_3f do
      if (string.sub(s, j, j) ~= "\"") then
        decode_error("expected object key string", j)
      else
      end
      local key, next_j = parse_string(s, j)
      local next_j0 = skip_ws(s, next_j)
      if (string.sub(s, next_j0, next_j0) ~= ":") then
        decode_error("expected ':'", next_j0)
      else
      end
      local val, next_j2 = parse_value(s, skip_ws(s, (next_j0 + 1)))
      obj[key] = val
      j = skip_ws(s, next_j2)
      local c = string.sub(s, j, j)
      if (c == ",") then
        j = skip_ws(s, (j + 1))
      elseif (c == "}") then
        done_3f = true
        j = (j + 1)
      else
        decode_error("expected ',' or '}'", j)
      end
    end
    return obj, j
  end
end
local function _24_(s, i)
  local j = skip_ws(s, i)
  local c = string.sub(s, j, j)
  if (c == "{") then
    return parse_object(s, j)
  elseif (c == "[") then
    return parse_array(s, j)
  elseif (c == "\"") then
    return parse_string(s, j)
  elseif (c == "t") then
    return parse_literal(s, j, "true", true)
  elseif (c == "f") then
    return parse_literal(s, j, "false", false)
  elseif (c == "n") then
    return parse_literal(s, j, "null", nil)
  elseif ((c == "-") or string.match(c, "%d")) then
    return parse_number(s, j)
  else
    return decode_error("unexpected character", j)
  end
end
parse_value = _24_
json.decode = function(s)
  local val, j = parse_value(s, 1)
  local j0 = skip_ws(s, j)
  if (j0 <= #s) then
    decode_error("trailing content", j0)
  else
  end
  return val
end
return json
