-- Comparador_de_Perspectivas.lua — Aseprite 1.3+
-- Giro de pose por indice, animaciones paralelas compactas y GIF con espejo automatico.

-- Modelo de grupos y perspectivas (sin dependencias de la interfaz de Aseprite).
local M = {}

local directionOrder = { S=1, SE=2, E=3, NE=4, N=5, NW=6, W=7, SW=8 }
local directionNames = {
  S="Down", SE="Down-Right", E="Right", NE="Up-Right",
  N="Up", NW="Up-Left", W="Left", SW="Down-Left",
}
local oppositeHorizontal = { SE="SW", E="W", NE="NW", NW="NE", W="E", SW="SE" }

local directionAliases = {
  S  = { "s", "south", "sur", "down", "d", "front", "forward", "abajo", "frente", "frontal" },
  SE = { "se", "southeast", "sureste", "sudeste", "downright", "rightdown", "dr", "rd",
         "frontright", "rightfront", "abajoderecha", "derechaabajo", "frentederecha" },
  E  = { "e", "east", "este", "right", "r", "side", "derecha" },
  NE = { "ne", "northeast", "noreste", "up right", "rightup", "ur", "ru",
         "backright", "rightback", "arribaderecha", "derechaarriba", "espaldaderecha" },
  N  = { "n", "north", "norte", "up", "u", "back", "arriba", "espalda", "atras", "detras" },
  NW = { "nw", "no", "northwest", "noroeste", "upleft", "leftup", "ul", "lu",
         "backleft", "leftback", "arribaizquierda", "izquierdaarriba", "espaldaizquierda" },
  W  = { "w", "o", "west", "oeste", "left", "l", "izquierda", "i" },
  SW = { "sw", "so", "southwest", "suroeste", "sudoeste", "downleft", "leftdown", "dl", "ld",
         "frontleft", "leftfront", "abajoizquierda", "izquierdaabajo", "frenteizquierda" },
}

local accents = {
  ["á"]="a", ["Á"]="a", ["é"]="e", ["É"]="e", ["í"]="i", ["Í"]="i",
  ["ó"]="o", ["Ó"]="o", ["ú"]="u", ["Ú"]="u", ["ü"]="u", ["Ü"]="u",
  ["ñ"]="n", ["Ñ"]="n",
}

local function normalizeDirectionName(name)
  if type(name) ~= "string" then return "" end
  for accent, plain in pairs(accents) do name = name:gsub(accent, plain) end
  name = name:lower():gsub("[^a-z0-9]+", " ")
  return name:match("^%s*(.-)%s*$")
end

local aliasToDirection = {}
for direction, aliases in pairs(directionAliases) do
  for _, name in ipairs(aliases) do
    aliasToDirection[normalizeDirectionName(name):gsub(" ", "")] = direction
  end
end

-- Reconoce nombres completos, o una perspectiva junto al nombre de su animacion
-- (por ejemplo, U-Walk). Evita confundir una letra dentro de otra palabra.
function M.directionOf(name, animationName)
  local normalized = normalizeDirectionName(name)
  local direct = aliasToDirection[normalized:gsub(" ", "")]
  if direct then return direct end
  local animation = normalizeDirectionName(animationName)
  if animation == "" then return nil end

  local prefix = animation .. " "
  local suffix = " " .. animation
  if normalized:sub(1, #prefix) == prefix then
    return aliasToDirection[normalized:sub(#prefix + 1):gsub(" ", "")]
  end
  if normalized:sub(-#suffix) == suffix then
    return aliasToDirection[normalized:sub(1, #normalized - #suffix):gsub(" ", "")]
  end
  return nil
end

local function sortNodes(nodes)
  table.sort(nodes, function(a, b)
    if a.from ~= b.from then return a.from < b.from end
    if a.length ~= b.length then return a.length > b.length end
    return a.index < b.index
  end)
end

local function buildTagTree(spr)
  local nodes = {}
  if not spr then return nodes end
  for index, tag in ipairs(spr.tags or {}) do
    local ok, first, last, name, aniDir, color, repeats = pcall(function()
      local c = tag.color
      local copyColor = c and Color{r=c.red, g=c.green, b=c.blue, a=255} or nil
      local rep = 0
      pcall(function() rep = tonumber(tag.repeats) or 0 end)
      return tag.fromFrame.frameNumber, tag.toFrame.frameNumber, tag.name, tag.aniDir, copyColor, rep
    end)
    if ok and type(first) == "number" and type(last) == "number" and first > 0 and last >= first then
      nodes[#nodes + 1] = {
        name = type(name) == "string" and name ~= "" and name or "Tag",
        from = first, to = last, length = last-first+1,
        index = index, children = {}, aniDir = aniDir, color = color, repeats = repeats or 0,
      }
    end
  end

  -- Aseprite representa todos los tags mediante sus rangos de fotogramas.
  -- Se usa el ancestro mas estrecho; para rangos exactos se respeta el orden
  -- de tags, igual al navegador Grupos_de_Frames y a Exportar_Prendas.
  for _, child in ipairs(nodes) do
    local parent
    for _, candidate in ipairs(nodes) do
      if candidate ~= child and candidate.from <= child.from and candidate.to >= child.to
        and (candidate.length > child.length or
             (candidate.length == child.length and candidate.index < child.index)) then
        if not parent or candidate.length < parent.length or
          (candidate.length == parent.length and candidate.index > parent.index) then
          parent = candidate
        end
      end
    end
    if parent then
      child.parent = parent
      parent.children[#parent.children + 1] = child
    end
  end
  for _, node in ipairs(nodes) do sortNodes(node.children) end
  sortNodes(nodes)
  return nodes
end

local function nodePath(node)
  local segments = {node.name}
  local parent = node.parent
  while parent do
    table.insert(segments, 1, parent.name)
    parent = parent.parent
  end
  return table.concat(segments, " / ")
end

local function childGroupHasDirections(node)
  for _, child in ipairs(node.children) do
    if M.directionOf(child.name, node.name) then return true end
  end
  return false
end

function M.buildGroups(spr)
  local groups = {}
  local labelCounts = {}

  for _, node in ipairs(buildTagTree(spr)) do
    if #node.children >= 2 then
      local perspectives = {}
      local recognized = 0
      local hasNestedDirectionGroups = false
      local nodeIsDirection = M.directionOf(node.name, node.parent and node.parent.name or nil) ~= nil

      for _, child in ipairs(node.children) do
        local direction = M.directionOf(child.name, node.name)
        -- Si un grupo contiene Walk/Run, sus hijos con perspectivas propias son
        -- grupos de animacion, no perspectivas del contenedor.
        if not direction and childGroupHasDirections(child) then
          hasNestedDirectionGroups = true
        else
          -- Solo adopta un unico hijo como rango si cubre exactamente el mismo
          -- tramo y no es una subetiqueta de repeticion interna.
          local range = child
          local subtags = {}
          if #child.children == 1
              and child.children[1].from == child.from
              and child.children[1].to == child.to
              and (child.children[1].repeats or 0) == 0
              and not direction then
            range = child.children[1]
            direction = M.directionOf(range.name, node.name)
          elseif #child.children >= 1 then
            for _, sub in ipairs(child.children) do
              subtags[#subtags + 1] = {
                name = sub.name, from = sub.from, to = sub.to,
                length = sub.length, aniDir = sub.aniDir, repeats = sub.repeats or 0,
              }
            end
          end
          if direction then recognized = recognized + 1 end
          perspectives[#perspectives + 1] = {
            name = child.name, from = range.from, to = range.to,
            length = range.length, direction = direction, aniDir = range.aniDir,
            subtags = #subtags > 0 and subtags or nil,
          }
        end
      end

      -- Si este nodo ya es una perspectiva (ej. Down) y sus hijos no son direcciones,
      -- son subetiquetas internas de repeticion, no un grupo de animacion aparte.
      if #perspectives >= 2 and (recognized > 0 or (not hasNestedDirectionGroups and not nodeIsDirection)) then
        local base = nodePath(node) .. " [" .. node.from .. "-" .. node.to .. "]"
        labelCounts[base] = (labelCounts[base] or 0) + 1
        local label = base
        if labelCounts[base] > 1 then
          label = label .. " (" .. labelCounts[base] .. ")"
        end
        groups[#groups + 1] = {
          key = label, label = label, name = node.name,
          from = node.from, to = node.to, color = node.color, repeats = node.repeats or 0,
          perspectives = perspectives,
        }
      end
    end
  end
  return groups
end

function M.makePerspectives(group, mirrorEnabled)
  local result, counts = {}, {}
  if not group then return result end

  for _, perspective in ipairs(group.perspectives or {}) do
    local copy = {}
    for key, value in pairs(perspective) do copy[key] = value end
    copy.mirrored = false
    result[#result + 1] = copy
    local direction = copy.direction
    if direction and directionOrder[direction] then
      counts[direction] = (counts[direction] or 0) + 1
    end
  end

  if mirrorEnabled then
    local originalCount = #result
    for index = 1, originalCount do
      local source = result[index]
      local target = oppositeHorizontal[source.direction]
      -- Solo reflejar una direccion de origen inequívoca, si falta su opuesta.
      if target and counts[source.direction] == 1 and not counts[target] then
        result[#result + 1] = {
          name = directionNames[target], from = source.from, to = source.to,
          length = source.length, direction = target, mirrored = true,
          sourceName = source.name, aniDir = source.aniDir, subtags = source.subtags,
        }
        counts[target] = 1
      end
    end
  end

  -- Conservar el orden del timeline entre nombres sin direccion y duplicados.
  local rank = {}
  for index, perspective in ipairs(result) do rank[perspective] = index end
  table.sort(result, function(a, b)
    local aOrder = directionOrder[a.direction] or 9
    local bOrder = directionOrder[b.direction] or 9
    if aOrder ~= bOrder then return aOrder < bOrder end
    return rank[a] < rank[b]
  end)
  return result
end

function M.findGroup(groups, frameNumber, previousKey)
  local previous, closest
  for _, group in ipairs(groups or {}) do
    if group.key == previousKey then previous = group end
    if frameNumber and frameNumber >= group.from and frameNumber <= group.to then
      if not closest or group.to-group.from < closest.to-closest.from then
        closest = group
      end
    end
  end
  if previous and (not frameNumber or
      (frameNumber >= previous.from and frameNumber <= previous.to)) then
    return previous
  end
  return closest or previous or (groups and groups[1])
end

-- Composicion nativa y recorte compartido de todas las perspectivas.
-- Una unica posicion por direccion entre todas las animaciones.
-- Se agrega al modelo existente (M, directionOrder, normalizeDirectionName).
function M.stableSlots(groups, mirrorEnabled)
  local slots, slotByKey, groupMaps = {}, {}, {}

  for _, group in ipairs(groups or {}) do
    local byKey, occurrences = {}, {}

    for _, p in ipairs(M.makePerspectives(group, mirrorEnabled)) do
      local direction = directionOrder[p.direction] and p.direction or nil
      local normalized = normalizeDirectionName(p.name)
      if normalized == "" then normalized = (p.name or ""):lower() end
      local base = direction and ("dir:" .. direction) or ("name:" .. normalized)
      local occurrence = (occurrences[base] or 0) + 1
      occurrences[base] = occurrence
      local key = base .. ":" .. occurrence
      local slot = slotByKey[key]

      if not slot then
        slot = {
          key=key, name=p.name, direction=direction,
          occurrence=occurrence, order=#slots+1,
        }
        slotByKey[key] = slot
        slots[#slots+1] = slot
      end

      p.slotKey = key
      byKey[key] = p
    end

    groupMaps[group.key] = byKey
  end

  -- Las direcciones cardinales conservan su lugar. Los nombres ambiguos
  -- siguen el orden de su primera aparicion en la lista de animaciones.
  table.sort(slots, function(a, b)
    local aRank = directionOrder[a.direction] or 9
    local bRank = directionOrder[b.direction] or 9
    if aRank ~= bRank then return aRank < bRank end
    if a.direction and a.direction == b.direction then
      return a.occurrence < b.occurrence
    end
    return a.order < b.order
  end)

  local aligned = {}
  for _, group in ipairs(groups or {}) do
    local perspectives = {}
    for i, slot in ipairs(slots) do
      perspectives[i] = groupMaps[group.key][slot.key] or {
        slotKey=slot.key, name=slot.name, direction=slot.direction,
        from=1, to=0, length=0, absent=true, mirrored=false,
      }
    end
    aligned[group.key] = perspectives
  end
  return slots, aligned
end

local Render = {}
local RenderModel = {}
RenderModel.__index = RenderModel

local function newRgbImage(w, h)
  return Image{ width = w, height = h, colorMode = ColorMode.RGB }
end

local renderingWithoutBg = false

local function isIgnoredBgLayer(layer)
  if not layer then return false end
  if layer.isBackground then return true end
  local n = (layer.name or ""):lower():match("^%s*(.-)%s*$") or ""
  if n == "" then return false end
  if n == "bg" or n:match("^bg[%s_%-%d%.]") then return true end
  if n:find("background", 1, true) then return true end
  if n:find("backdrop", 1, true) then return true end
  if n:find("fondo", 1, true) then return true end
  return false
end

local function withHiddenBgLayers(spr, fn)
  if not spr or not spr.layers then return fn() end
  local hidden = {}
  local function scan(layers)
    for _, lyr in ipairs(layers) do
      if lyr.isVisible and isIgnoredBgLayer(lyr) then
        hidden[#hidden + 1] = lyr
      elseif lyr.isGroup and lyr.isVisible and lyr.layers then
        scan(lyr.layers)
      end
    end
  end
  scan(spr.layers)
  if #hidden == 0 then return fn() end
  local prevFlag = renderingWithoutBg
  renderingWithoutBg = true
  local ok, res = pcall(function()
    for _, lyr in ipairs(hidden) do lyr.isVisible = false end
    return fn()
  end)
  -- Restaurar tambien si Aseprite interrumpe el cambio de visibilidad.
  for _, lyr in ipairs(hidden) do
    local restored, reason = pcall(function() lyr.isVisible = true end)
    if not restored and ok then ok, res = false, reason end
  end
  renderingWithoutBg = prevFlag
  if not ok then error(res, 0) end
  return res
end

-- El ojo de una capa puede cambiar sin emitir un cambio de pixeles.
function Render.visibility(spr)
  local flags = {}
  local function visit(layers)
    for _, layer in ipairs(layers) do
      if not isIgnoredBgLayer(layer) then
        flags[#flags+1] = layer.isVisible and "1" or "0"
        if layer.isGroup and layer.isVisible then visit(layer.layers) end
      end
    end
  end
  visit(spr.layers)
  return table.concat(flags)
end

function Render.new(spr, perspectives, fixCenter, canvasOnly)
  -- Reunir los frames necesarios. Un frame puede aparecer en la vista
  -- original, la vista en espejo, o ambas.
  local frames = {}
  local frameCount = #spr.frames
  for _, p in ipairs(perspectives) do
    local first = math.max(1, p.from)
    local last = math.min(frameCount, p.to)
    for frameNum = first, last do
      local flags = frames[frameNum]
      if not flags then
        flags = {}
        frames[frameNum] = flags
      end
      if p.mirrored then flags.mirror = true else flags.original = true end
    end
  end

  -- drawSprite compone en RGB, incluida la paleta de sprites indexados,
  -- y mantiene la posicion real de cada cel, el orden y la visibilidad.
  local scratch
  local originX, originY = 0, 0
  local right, bottom = spr.width, spr.height
  local function includeCels(layers)
    for _, layer in ipairs(layers) do
      if layer.isVisible then
        if layer.isGroup then
          includeCels(layer.layers)
        elseif layer.isImage then
          for frameNum in pairs(frames) do
            local cel = layer:cel(frameNum)
            if cel then
              local rect = cel.bounds
              originX = math.min(originX, rect.x)
              originY = math.min(originY, rect.y)
              right = math.max(right, rect.x + rect.width)
              bottom = math.max(bottom, rect.y + rect.height)
            end
          end
        end
      end
    end
  end
  -- Conservar los pixeles ya compuestos al medir. El espejo comparte el original.
  local snapshots = {}
  local remaining = canvasOnly and 0 or 16 * 1024 * 1024
  local complete = true
  local frameBounds = {}
  local minX, minY = spr.width, spr.height
  local maxX, maxY = -1, -1
  local function extend(x, y, w, h)
    minX = math.min(minX, x)
    minY = math.min(minY, y)
    maxX = math.max(maxX, x + w - 1)
    maxY = math.max(maxY, y + h - 1)
  end
  withHiddenBgLayers(spr, function()
    -- La hoja 1x usa celdas del tamano exacto del lienzo.
    if not canvasOnly then includeCels(spr.layers) end
    scratch = newRgbImage(right - originX, bottom - originY)
    for frameNum, flags in pairs(frames) do
      scratch:clear()
      scratch:drawSprite(spr, frameNum, Point(-originX, -originY))
      local b = scratch:shrinkBounds()
      if b.width > 0 and b.height > 0 then
        local bytes = 4 * b.width * b.height
        if bytes <= remaining then
          local copy = newRgbImage(b.width, b.height)
          copy:drawImage(scratch, Point(-b.x, -b.y), 255, BlendMode.NORMAL)
          snapshots[frameNum] = copy
          remaining = remaining - bytes
        else
          complete = false
        end
        b = {x=b.x+originX, y=b.y+originY, width=b.width, height=b.height}
        frameBounds[frameNum] = b
        if flags.original then
          extend(b.x, b.y, b.width, b.height)
        end
        if flags.mirror then
          extend(spr.width - b.x - b.width, b.y, b.width, b.height)
        end
      end
    end
  end)

  -- Los frames vacios mantienen una celda valida. El recorte es comun
  -- a todas las poses, nunca se centra cada pose por separado.
  if maxX < minX or maxY < minY then
    minX, minY, maxX, maxY = 0, 0, spr.width - 1, spr.height - 1
  end
  if fixCenter then
    -- Centro del lienzo como punto fijo de registro, incluso si cambia el tag.
    minX = math.min(minX, spr.width-1-maxX)
    minY = math.min(minY, spr.height-1-maxY)
    maxX, maxY = spr.width-1-minX, spr.height-1-minY
  end
  local w, h = maxX - minX + 1, maxY - minY + 1

  return setmetatable({
    sprite = spr,
    x = minX,
    y = minY,
    width = w,
    height = h,
    frameBounds = frameBounds,
    snapshots = snapshots,
    complete = complete,
    visibility = Render.visibility(spr),
    cache = {},
    cacheOrder = {},
    -- Limite de 48 imagenes o aproximadamente 16 MiB de pixeles.
    cacheLimit = math.min(48, math.max(1, math.floor(16 * 1024 * 1024 / (4 * w * h)))),
  }, RenderModel)
end

function RenderModel:get(perspective, index)
  if type(index) ~= "number" or index < 1 or index ~= math.floor(index)
      or index > perspective.length then
    return nil
  end
  local frameNum = perspective.from + index - 1
  if frameNum > perspective.to or frameNum > #self.sprite.frames then
    return nil
  end
  local key = tostring(frameNum) .. (perspective.mirrored and ":M" or ":N")
  local cached = self.cache[key]
  if cached then return cached end

  local img = newRgbImage(self.width, self.height)
  local sourceX = self.x
  if perspective.mirrored then
    sourceX = self.sprite.width - self.x - self.width
  end
  local bounds = self.frameBounds[frameNum]
  local snapshot = self.snapshots[frameNum]
  if snapshot then
    img:drawImage(snapshot, Point(bounds.x - sourceX, bounds.y - self.y), 255, BlendMode.NORMAL)
  elseif bounds then
    -- Solo volver al documento si el fotograma excedio el presupuesto de memoria.
    withHiddenBgLayers(self.sprite, function()
      img:drawSprite(self.sprite, frameNum, Point(-sourceX, -self.y))
    end)
  end
  if perspective.mirrored then img:flip(FlipType.HORIZONTAL) end

  self.cache[key] = img
  self.cacheOrder[#self.cacheOrder + 1] = key
  if #self.cacheOrder > self.cacheLimit then
    local oldest = table.remove(self.cacheOrder, 1)
    self.cache[oldest] = nil
  end
  return img
end

-- Distribucion de direcciones alrededor de un centro comun. Los radios
-- permiten separar las celdas incluso al comparar poses muy altas.
-- Geometria compacta. Cada rectangulo de celda conserva el mismo tamano y
-- alineacion; se evita solapar celdas incluso durante el ciclo completo.
-- Cotas de arte por perspectiva relativas al recorte comun. Render.new ya
-- guarda los shrinkBounds nativos por frame en self.frameBounds.
function RenderModel:perspectiveBounds(p)
  if not self.frameBounds or not p.from or not p.to then
    return { x=0, y=0, width=self.width, height=self.height }
  end
  local minX,minY,maxX,maxY = math.huge,math.huge,-math.huge,-math.huge
  for frameNum=p.from,p.to do
    local b = self.frameBounds[frameNum]
    if b and b.width>0 and b.height>0 then
      local x = p.mirrored and self.sprite.width-b.x-b.width or b.x
      minX,minY=math.min(minX,x),math.min(minY,b.y)
      maxX,maxY=math.max(maxX,x+b.width),math.max(maxY,b.y+b.height)
    end
  end
  if maxX<=minX or maxY<=minY then return nil end
  return {x=minX-self.x,y=minY-self.y,width=maxX-minX,height=maxY-minY}
end

local function unionBounds(a,b)
  if not a then return b end
  if not b then return a end
  local x,y=math.min(a.x,b.x),math.min(a.y,b.y)
  return {
    x=x,y=y,
    width=math.max(a.x+a.width,b.x+b.width)-x,
    height=math.max(a.y+a.height,b.y+b.height)-y,
  }
end

local compass = { N=true, NE=true, E=true, SE=true, S=true, SW=true, W=true, NW=true }
local diagonals = { NE=true, SE=true, SW=true, NW=true }

-- Pasar todas las perspectivas de todos los grupos a esta funcion y la
-- union obtenida a ringLayout conserva los mismos sitios entre animaciones.
-- false marca una direccion existente cuyo arte esta completamente vacio.
function Render.directionBounds(model,perspectives)
  local bounds={}
  for _,p in ipairs(perspectives) do
    local direction=p.direction
    if compass[direction] then
      local b=RenderModel.perspectiveBounds(model,p)
      bounds[direction]=unionBounds(bounds[direction],b) or false
    end
  end
  return bounds
end

local function ringMargin(width,height,positions,model,centerX,centerY,artBounds,reflection,refH,crop)
  local baseDim = refH or math.min(model.width,model.height)
  local margin=math.max(2,math.min(6,math.ceil(baseDim*0.06)))
  local extraSides,extraTop,extraBottom=0,0,0
  if reflection then
    extraBottom=math.max(6,math.min(20,math.floor((refH or model.height)*0.30+0.5)))
    extraTop=math.max(2,math.min(10,math.floor(extraBottom*0.45+0.5)))
    extraSides=math.max(2,math.min(12,math.floor(extraBottom*0.60+0.5)))
  end
  local cl = crop and crop.l or 0
  local cr = crop and crop.r or 0
  local ct = crop and crop.t or 0
  local cb = crop and crop.b or 0
  local ox=margin+extraSides+cl
  local oy=margin+extraTop+ct
  for _,position in ipairs(positions) do
    position.x=position.x+ox
    position.y=position.y+oy
  end
  local finalW = math.max(8, width + 2*(margin+extraSides) + cl + cr)
  local finalH = math.max(8, height + 2*margin + extraTop + extraBottom + ct + cb)
  return {
    width=finalW,height=finalH,positions=positions,
    centerX=(centerX or width/2)+ox,centerY=(centerY or height/2)+oy,
    artBounds=artBounds,
  }
end

local function compactOffsets(w,h,pad,hasDiagonals)
  local stepX,stepY=w+pad,h+pad
  local aspect=h/w
  local dx,dy=stepX,stepY
  local rx,ry
  if not hasDiagonals then
    if aspect>=1 then
      rx,ry=stepX,math.ceil(stepY*0.7)
    else
      rx,ry=math.ceil(stepX*0.7),stepY
    end
  elseif aspect>=1.3 then
    dy=math.ceil(stepY/2)
    rx,ry=2*stepX,dy+math.max(1,math.ceil(stepY*0.2))
  elseif aspect<=1/1.3 then
    dx=math.ceil(stepX/2)
    rx,ry=dx+math.max(1,math.ceil(stepX*0.2)),2*stepY
  else
    rx=dx+math.max(1,math.ceil(stepX*0.15))
    ry=dy+math.max(1,math.ceil(stepY*0.15))
  end
  return rx,ry,dx,dy
end

local function separated(a,offsetA,b,offsetB,pad)
  if not a or not b then return true end
  local ax,ay=a.x+offsetA[1],a.y+offsetA[2]
  local bx,by=b.x+offsetB[1],b.y+offsetB[2]
  return ax+a.width+pad<=bx or bx+b.width+pad<=ax
      or ay+a.height+pad<=by or by+b.height+pad<=ay
end

-- Acercar E/W simetricamente hasta donde las cotas REALES de arte lo
-- permitan, conservando una pequena separacion entre todas las animaciones.
local function bringSidesInward(offsets,bounds,rx,dx,hasDiagonals,w,pad)
  if bounds.E==nil and bounds.W==nil then return rx end
  local maxShift=math.min(
    math.max(1,math.floor(w*0.30+0.5)),
    rx-(hasDiagonals and dx or 1))
  for shift=maxShift,1,-1 do
    offsets.E[1],offsets.W[1]=rx-shift,-rx+shift
    local safe=true
    for direction,sideBounds in pairs(bounds) do
      if direction~="E" then
        if not separated(bounds.E,offsets.E,sideBounds,offsets[direction],pad) then
          safe=false; break
        end
      end
      if direction~="W" then
        if not separated(bounds.W,offsets.W,sideBounds,offsets[direction],pad) then
          safe=false; break
        end
      end
    end
    if safe then return rx-shift end
  end
  offsets.E[1],offsets.W[1]=rx,-rx
  return rx
end

function Render.ringLayout(model,perspectives,pad,globalDirectionBounds,spacingPct,roundnessPct,reflection,crop)
  local count=#perspectives
  local w,h=model.width,model.height
  pad=math.max(0,math.floor(pad or 1))
  local scale=math.max(0.2,math.min(3.0,(spacingPct or 100)/100))
  local roundT=math.max(0,math.min(1,(roundnessPct or 0)/100))
  if count==0 then return {width=w,height=h,positions={}} end

  local bounds=Render.directionBounds(model,perspectives)
  if globalDirectionBounds then
    for d,b in pairs(globalDirectionBounds) do
      if compass[d] then bounds[d]=unionBounds(bounds[d],b) or false end
    end
  end
  local hasDiagonals,recognized=false,false
  for d in pairs(bounds) do
    recognized=true
    if diagonals[d] then hasDiagonals=true end
  end

  local positions,artBounds={},{}
  for i,p in ipairs(perspectives) do
    artBounds[i]=RenderModel.perspectiveBounds(model,p) or false
  end
  if not recognized then
    local normalized,factor={},0
    for i=1,count do
      local angle=-math.pi/2+2*math.pi*(i-1)/count
      normalized[i]={x=math.cos(angle),y=math.sin(angle)}
    end
    for i=1,count do
      for j=i+1,count do
        local a,b=normalized[i],normalized[j]
        local separation=math.max(math.abs(a.x-b.x),math.abs(a.y-b.y))
        factor=math.max(factor,1/separation)
      end
    end
    local rx=math.max(1,math.floor(math.ceil((w+pad+1)*factor)*scale+0.5))
    local ry=math.max(1,math.floor(math.ceil((h+pad+1)*factor)*scale+0.5))
    local minX,minY,maxX,maxY=math.huge,math.huge,-math.huge,-math.huge
    for i,p in ipairs(normalized) do
      local x=math.floor(rx*p.x+0.5)
      local y=math.floor(ry*p.y+0.5)
      positions[i]={x=x,y=y}
      minX,minY=math.min(minX,x),math.min(minY,y)
      maxX,maxY=math.max(maxX,x+w),math.max(maxY,y+h)
    end
    for _,p in ipairs(positions) do p.x=p.x-minX; p.y=p.y-minY end
    return ringMargin(maxX-minX,maxY-minY,positions,model,nil,nil,artBounds,reflection,nil,crop)
  end

  local cellW,cellH=0,0
  for _,b in pairs(bounds) do
    if type(b)=="table" and b.width and b.height then
      cellW=math.max(cellW,b.width)
      cellH=math.max(cellH,b.height)
    end
  end
  if cellW<=0 or cellH<=0 then cellW,cellH=w,h end

  local rx,ry,dx,dy=compactOffsets(cellW,cellH,pad,hasDiagonals)
  local offsets={
    N={0,-ry},NE={dx,-dy},E={rx,0},SE={dx,dy},
    S={0,ry},SW={-dx,dy},W={-rx,0},NW={-dx,-dy},
  }
  rx=bringSidesInward(offsets,bounds,rx,dx,hasDiagonals,cellW,pad)
  if roundT>0 then
    local radius=math.max(rx,ry)
    local diag=radius*0.70710678
    local circle={
      N={0,-radius}, NE={diag,-diag}, E={radius,0}, SE={diag,diag},
      S={0,radius}, SW={-diag,diag}, W={-radius,0}, NW={-diag,-diag},
    }
    local maxX,maxY=1,1
    for dir,off in pairs(offsets) do
      local c=circle[dir]
      off[1]=math.floor(off[1]*(1-roundT)+c[1]*roundT+0.5)
      off[2]=math.floor(off[2]*(1-roundT)+c[2]*roundT+0.5)
      maxX=math.max(maxX,math.abs(off[1]))
      maxY=math.max(maxY,math.abs(off[2]))
    end
    rx,ry=maxX,maxY
  end
  if scale~=1 then
    local maxX,maxY=1,1
    for _,off in pairs(offsets) do
      off[1]=math.floor(off[1]*scale+0.5)
      off[2]=math.floor(off[2]*scale+0.5)
      maxX=math.max(maxX,math.abs(off[1]))
      maxY=math.max(maxY,math.abs(off[2]))
    end
    rx,ry=maxX,maxY
  end
  local width,height=2*rx+w,2*ry+h
  local centerX,centerY=rx+w/2,ry+h/2
  local used,extra={},{}
  for i,p in ipairs(perspectives) do
    local direction=p.direction
    local offset=offsets[direction]
    if offset and not used[direction] then
      positions[i]={x=rx+offset[1],y=ry+offset[2]}
      used[direction]=true
    else
      extra[#extra+1]=i
    end
  end
  if #extra>0 then
    local cols=math.max(1,math.floor((width+pad)/(w+pad)))
    local rowCount=math.ceil(#extra/cols)
    local extraY=height+pad
    for j,index in ipairs(extra) do
      local row=math.floor((j-1)/cols)
      local col=(j-1)%cols
      local rowLength=math.min(cols,#extra-row*cols)
      local rowWidth=rowLength*w+(rowLength-1)*pad
      positions[index]={
        x=math.floor((width-rowWidth)/2)+col*(w+pad),
        y=extraY+row*(h+pad),
      }
    end
    height=extraY+rowCount*h+(rowCount-1)*pad
  end
  -- Recorta espacio vacio usando las cotas reales del arte de cada direccion (en Centro fijo usa la union global).
  local minX,minY,maxX,maxY=math.huge,math.huge,-math.huge,-math.huge
  for i,pos in ipairs(positions) do
    local p=perspectives[i]
    if pos and p and (not p.absent or globalDirectionBounds~=nil) then
      local b = (globalDirectionBounds and p.direction and globalDirectionBounds[p.direction])
        or (bounds and p.direction and bounds[p.direction])
        or artBounds[i]
      if type(b) == "table" and b.width and b.height and b.width > 0 and b.height > 0 then
        minX=math.min(minX,pos.x+b.x)
        minY=math.min(minY,pos.y+b.y)
        maxX=math.max(maxX,pos.x+b.x+b.width)
        maxY=math.max(maxY,pos.y+b.y+b.height)
      else
        minX=math.min(minX,pos.x)
        minY=math.min(minY,pos.y)
        maxX=math.max(maxX,pos.x+w)
        maxY=math.max(maxY,pos.y+h)
      end
    end
  end
  if maxX>minX and maxY>minY then
    for _,pos in ipairs(positions) do
      if pos then pos.x=pos.x-minX; pos.y=pos.y-minY end
    end
    width,height=maxX-minX,maxY-minY
    centerX,centerY=centerX-minX,centerY-minY
  end
  return ringMargin(width,height,positions,model,centerX,centerY,artBounds,reflection,cellH,crop)
end

local depthRank = { N=1, NE=2, NW=2, E=3, W=3, SE=4, SW=4, S=5 }

function Render.depthOrder(perspectives)
  local order = {}
  for i = 1, #perspectives do order[i] = i end
  table.sort(order, function(a, b)
    local ra = depthRank[perspectives[a] and perspectives[a].direction] or 0
    local rb = depthRank[perspectives[b] and perspectives[b].direction] or 0
    if ra ~= rb then return ra < rb end
    return a < b
  end)
  return order
end

local function flipImageVertical(src)
  local flipped = Image(src.width, src.height, src.colorMode)
  flipped:clear(0)
  local ok = pcall(function()
    flipped:drawImage(src, Point(0, 0), 255, BlendMode.NORMAL)
    flipped:flip(FlipType.VERTICAL)
  end)
  if ok then return flipped end
  local h = src.height
  for y = 0, h - 1 do
    local dy = h - 1 - y
    for x = 0, src.width - 1 do
      local px = src:getPixel(x, y)
      if px ~= 0 then flipped:putPixel(x, dy, px) end
    end
  end
  return flipped
end

local function reflectionFootY(model, perspective, ordinal, fallbackH)
  if model and perspective and model.frameBounds then
    -- Usa el frame 1 de la perspectiva como linea de suelo fija (si esta vacio, el primer frame con pixeles).
    local fb = model.frameBounds[perspective.from]
    if fb and fb.height > 0 then
      return (fb.y + fb.height) - model.y
    end
    for f = perspective.from + 1, perspective.to do
      local f2 = model.frameBounds[f]
      if f2 and f2.height > 0 then
        return (f2.y + f2.height) - model.y
      end
    end
  end
  local b = model and perspective and model:perspectiveBounds(perspective)
  return b and (b.y + b.height) or fallbackH
end

function Render.composeRing(model, perspectives, indices, layout, reflection, reflectionOpacity, drawGuides)
  local result = newRgbImage(layout.width, layout.height)
  local order = Render.depthOrder(perspectives)
  if reflection then
    local alpha = math.max(1, math.min(255, math.floor((reflectionOpacity or 10) * 255 / 100 + 0.5)))
    for _, i in ipairs(order) do
      local perspective = perspectives[i]
      local ordinal = indices[i]
      local image = model:get(perspective, ordinal)
      local position = layout.positions[i]
      if image and position then
        local footY = reflectionFootY(model, perspective, ordinal, image.height)
        local flipped = flipImageVertical(image)
        result:drawImage(flipped, Point(position.x, position.y + 2 * footY - image.height - 1), alpha, BlendMode.NORMAL)
      end
    end
  end
  if drawGuides then drawGuides(result) end
  for _, i in ipairs(order) do
    local perspective = perspectives[i]
    local image = model:get(perspective, indices[i])
    local position = layout.positions[i]
    if image and position then
      result:drawImage(image, Point(position.x, position.y), 255, BlendMode.NORMAL)
    end
  end
  return result
end

-- Exporta las composiciones de la vista sin guardar el documento fuente.
local Export = {}

function Export.gif(filename, scenes, render)
  if #scenes == 0 then return false, "No hay fotogramas que exportar." end

  local sourceSprite = app.activeSprite
  local sourceFrame = app.activeFrame
  local sourceLayer = app.activeLayer
  local temporarySprite = nil

  local ok, err = pcall(function()
    -- Renderizar TODOS los fotogramas ANTES de crear temporarySprite,
    -- para que app.activeSprite siga siendo sourceSprite durante el render completo!
    local images = {}
    local width, height = nil, nil
    for index, scene in ipairs(scenes) do
      if type(scene.duration) ~= "number" or scene.duration <= 0
          or scene.duration ~= scene.duration or scene.duration == math.huge then
        error("Duración de fotograma inválida.")
      end
      local image = render(scene)
      if image.colorMode ~= ColorMode.RGB then
        error("La composición GIF debe estar en modo RGB.")
      end
      if not width then
        width, height = image.width, image.height
      elseif image.width ~= width or image.height ~= height then
        error("Todos los fotogramas GIF deben tener las mismas dimensiones y modo RGB.")
      end
      images[index] = image
    end

    temporarySprite = Sprite(width, height, ColorMode.RGB)
    local layer = temporarySprite.layers[1]

    for index, scene in ipairs(scenes) do
      local frame = index == 1 and temporarySprite.frames[1] or temporarySprite:newEmptyFrame()
      local old = layer:cel(frame)
      if old then temporarySprite:deleteCel(old) end
      temporarySprite:newCel(layer, frame, images[index], Point(0, 0))
      frame.duration = scene.duration
    end

    if not temporarySprite:saveAs(filename) then
      error("No se pudo guardar el archivo GIF.")
    end
  end)

  -- Sprite(...) activa otro documento. Cerrar siempre el temporal y devolver
  -- el sitio original, incluso si falla la composición o el guardado.
  local clean, cleanErr = true, nil
  if temporarySprite then
    clean, cleanErr = pcall(function() temporarySprite:close() end)
    local restored, restoreErr = pcall(function()
      if sourceSprite then app.activeSprite = sourceSprite end
      if sourceFrame then app.activeFrame = sourceFrame end
      if sourceLayer then app.activeLayer = sourceLayer end
    end)
    if not restored and clean then
      clean, cleanErr = false, restoreErr
    end
  end

  if not ok then return false, tostring(err) end
  if not clean then return false, "No se pudo restaurar el documento: " .. tostring(cleanErr) end
  return true
end

--------------------------------------------------------------------------------
-- Idioma compartido entre scripts de GoblinD (ES / EN)
--------------------------------------------------------------------------------
local LANG_FILE = (app.fs and app.fs.userConfigPath and app.fs.joinPath)
  and app.fs.joinPath(app.fs.userConfigPath, "goblind_lang.txt") or nil

local function readSharedLang()
  if not LANG_FILE then return "es" end
  local ok, f = pcall(io.open, LANG_FILE, "r")
  if ok and f then
    local txt = (f:read("*a") or ""):lower()
    f:close()
    if txt:find("en", 1, true) then return "en" end
    if txt:find("es", 1, true) then return "es" end
  end
  return nil
end

local function writeSharedLang(code)
  local v = (code == "en") and "en" or "es"
  if LANG_FILE then
    pcall(function()
      local f = io.open(LANG_FILE, "w")
      if f then f:write(v); f:close() end
    end)
  end
  return v
end

local LANG = readSharedLang()
if not LANG then
  local chosen = "es"
  local ld = Dialog{ title="Language / Idioma" }
  ld:label{ text="Choose your language / Elige tu idioma:" }
  ld:newrow()
  ld:button{ text="English", onclick=function() chosen = "en"; ld:close() end }
  ld:button{ text="Espanol", onclick=function() chosen = "es"; ld:close() end }
  ld:newrow()
  ld:label{ text="by GoblinD" }
  ld:show()
  LANG = writeSharedLang(chosen)
end

local function tr(es, en)
  return (LANG == "en") and en or es
end

--------------------------------------------------------------------------------
-- Ventana, reproducción y exportación de poses en círculo
--------------------------------------------------------------------------------
local F = {}
local PREF_KEY = "comparador_perspectivas"
local MODE_POSE = "Giro de pose"
local ROTATION_INTERVAL = 0.15
local MODE_PARALLEL = "Animacion paralela"
local NO_GROUP = tr("(Sin grupos de perspectivas)", "(No perspective groups)")
local ALL_GROUP = {key="__all_animations__", name=tr("Todas", "All"), label=tr("Todas", "All"), all=true}

-- El mismo comando permite cerrar la ventana, como en los otros scripts.
if _G.__COMPARADOR_PERSPECTIVAS_DLG then
  -- Un cierre y reapertura rapidos son normales. Reservar el rescate para dos ciclos.
  local now=os.time()
  local lastOpen=_G.__COMPARADOR_PERSPECTIVAS_REOPENED
  _G.__COMPARADOR_PERSPECTIVAS_CLOSED_AT=now
  _G.__COMPARADOR_PERSPECTIVAS_RESCUE=lastOpen and now-lastOpen<=2
  _G.__COMPARADOR_PERSPECTIVAS_REOPENED=nil
  local previous = _G.__COMPARADOR_PERSPECTIVAS_DLG
  if _G.__COMPARADOR_PERSPECTIVAS_SAVE then
    pcall(_G.__COMPARADOR_PERSPECTIVAS_SAVE)
  end
  pcall(function() previous:close() end)
  return
end
local closedAt=_G.__COMPARADOR_PERSPECTIVAS_CLOSED_AT
local quickOpen=closedAt and os.time()-closedAt<=2
local recoverWindow=quickOpen and _G.__COMPARADOR_PERSPECTIVAS_RESCUE
_G.__COMPARADOR_PERSPECTIVAS_REOPENED=quickOpen and not recoverWindow and os.time() or nil
_G.__COMPARADOR_PERSPECTIVAS_CLOSED_AT=nil
_G.__COMPARADOR_PERSPECTIVAS_RESCUE=nil

if not app.activeSprite then
  return app.alert(tr("Abre un sprite con tags de animacion y subtags de perspectiva.", "Open a sprite with animation tags and perspective subtags."))
end

local function plainTable(value)
  if type(value) ~= "table" and type(value) ~= "userdata" then return value end
  local result = {}
  local ok = pcall(function()
    for k, v in pairs(value) do result[k] = plainTable(v) end
  end)
  return ok and result or {}
end

local function allPrefs()
  if type(_G.__PAPERDOLL_WIN_PREFS) == "table" then return _G.__PAPERDOLL_WIN_PREFS end
  local preferences = {}
  pcall(function()
    local path = app.fs.joinPath(app.fs.userConfigPath, "paperdoll_windows.json")
    if app.fs.isFile(path) and json and json.decode then
      local file = io.open(path, "r")
      if file then
        local raw = file:read("*a")
        file:close()
        if raw and raw ~= "" then preferences = plainTable(json.decode(raw)) end
      end
    end
  end)
  if type(preferences) ~= "table" then preferences = {} end
  _G.__PAPERDOLL_WIN_PREFS = preferences
  return preferences
end

local saved = allPrefs()[PREF_KEY]
if type(saved) ~= "table" then saved = {} end
local function restoreBounds(entry)
  if type(entry) ~= "table" or type(entry.x) ~= "number" or type(entry.y) ~= "number" or
      type(entry.w) ~= "number" or type(entry.h) ~= "number" then return nil end
  if math.abs(entry.x) > 16000 or math.abs(entry.y) > 16000 then return nil end
  return Rectangle(entry.x, entry.y,
    math.max(330, math.min(4000, entry.w)), math.max(250, math.min(4000, entry.h)))
end

local dlg, playbackTimer, boundsTimer, siteListener, spriteListener
local closing, readyBounds, updating, exporting = false, false, false, false
local initialMode = saved.mode == MODE_PARALLEL and MODE_PARALLEL or MODE_POSE
-- Los dos modos comparten la misma ventana. Leer tambien preferencias antiguas.
local lastBounds = restoreBounds(saved)
  or restoreBounds(initialMode == MODE_POSE and saved.rotationBounds or saved.parallelBounds)
  or restoreBounds(saved.rotationBounds) or restoreBounds(saved.parallelBounds)
local boundsDirty = 0
local ZOOM_LEVELS = {1/256, 1/128, 1/64, 1/32, 1/16, 1/8, 1/4, 1/2, 3/4, 1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32}
local state = {
  sprite=nil, group=nil, groups={}, perspectives={}, model=nil, layout=nil,
  playlist={}, stable=nil, fixedCenter=saved.fixedCenter == true,
  mode=initialMode,
  mirror=saved.mirror ~= false,
  transparent=saved.transparent == true,
  reflection=saved.reflection == true,
  pixelGrid=saved.pixelGrid == true,
  onion=saved.onion == true, onionAngles=saved.onionAngles == true,
  onionPrev=saved.onionPrev ~= false, onionNext=saved.onionNext ~= false,
  onionOpacity=math.max(5,math.min(95,math.floor((tonumber(saved.onionOpacity) or 40)+0.5))),
  reflectionOpacity=math.max(5, math.min(95, math.floor((tonumber(saved.reflectionOpacity) or 10) + 0.5))),
  defaultAllRepeats=math.max(0, math.min(20, math.floor((tonumber(saved.defaultAllRepeats) or 0) + 0.5))),
  allRepeats=type(saved.allRepeats) == "table" and saved.allRepeats or {},
  crop={
    l=math.max(-200, math.min(200, math.floor((type(saved.crop)=="table" and tonumber(saved.crop.l) or 0) + 0.5))),
    r=math.max(-200, math.min(200, math.floor((type(saved.crop)=="table" and tonumber(saved.crop.r) or 0) + 0.5))),
    t=math.max(-200, math.min(200, math.floor((type(saved.crop)=="table" and tonumber(saved.crop.t) or 0) + 0.5))),
    b=math.max(-200, math.min(200, math.floor((type(saved.crop)=="table" and tonumber(saved.crop.b) or 0) + 0.5))),
  },
  background=Color{r=tonumber(saved.r) or 125, g=tonumber(saved.g) or 173, b=tonumber(saved.b) or 124, a=255},
  pose=1, maxPose=1, scene=1, scenes={}, elapsed=0, playing=true,
  rotationIndex=1, rotationScenes={}, rotationPlaying=true,
  rotationPingPong=saved.rotationPingPong ~= false,
  parallelPingPong=saved.parallelPingPong == true,
  altWheelFrames=saved.altWheelFrames ~= false,
  showOptions=saved.showOptions == true,
  speed=math.max(10, math.min(1000, math.floor((tonumber(saved.speed) or 100) + 0.5))),
  ringSpacing=math.max(20, math.min(300, math.floor((tonumber(saved.ringSpacing) or 100) + 0.5))),
  ringRoundness=math.max(0, math.min(100, math.floor((tonumber(saved.ringRoundness) or 0) + 0.5))),
  clock=os.clock(), dirtyAt=nil, warning=nil, error=nil, hover=nil,
  zones={}, previewRect=nil, stageRect=nil, viewScale=nil, lastFrameNum=nil,
  -- Cada apertura comienza encajando el lienzo; el zoom manual se conserva al alternar modos durante la sesion.
  viewZoom={},
  viewPan={[MODE_POSE]={x=0,y=0}, [MODE_PARALLEL]={x=0,y=0}},
  zoomDrag=nil,
}
local PAL = {
  surface=Color{r=37,g=37,b=37}, bar=Color{r=52,g=52,b=52},
  button=Color{r=71,g=71,b=71}, active=Color{r=62,g=124,b=204},
  line=Color{r=24,g=24,b=24}, text=Color{r=234,g=234,b=234},
  dim=Color{r=177,g=177,b=177}, checkerA=Color{r=67,g=67,b=67},
  checkerB=Color{r=52,g=52,b=52},
}

function F.repaint()
  if dlg and not closing then dlg:repaint() end
end

function F.captureBounds(nativeClose)
  if not readyBounds or closing or not dlg then return false end
  local ok, bounds = pcall(function() return dlg.bounds end)
  if not ok or not bounds or bounds.width < 330 or bounds.height < 250 then return false end
  -- Al desmontar la ventana nativa la posicion local puede volver a cero.
  if nativeClose and bounds.x==0 and bounds.y==0 then return false end
  if math.abs(bounds.x)>16000 or math.abs(bounds.y)>16000 then return false end
  if not lastBounds or bounds.x ~= lastBounds.x or bounds.y ~= lastBounds.y
      or bounds.width ~= lastBounds.width or bounds.height ~= lastBounds.height then
    lastBounds = Rectangle(bounds.x, bounds.y, bounds.width, bounds.height)
    boundsDirty = 2
    return true
  end
  return false
end

function F.savePrefs()
  local prefs = allPrefs()
  local entry = {
    mode=state.mode, mirror=state.mirror, transparent=state.transparent,
    reflection=state.reflection, reflectionOpacity=state.reflectionOpacity,
    pixelGrid=state.pixelGrid,
    onionAngles=state.onionAngles,
    onion=state.onion, onionPrev=state.onionPrev, onionNext=state.onionNext, onionOpacity=state.onionOpacity,
    defaultAllRepeats=state.defaultAllRepeats, allRepeats=state.allRepeats,
    crop=state.crop,
    rotationPingPong=state.rotationPingPong, parallelPingPong=state.parallelPingPong, fixedCenter=state.fixedCenter,
    altWheelFrames=state.altWheelFrames, showOptions=state.showOptions,
    speed=state.speed, ringSpacing=state.ringSpacing, ringRoundness=state.ringRoundness,
    r=state.background.red, g=state.background.green, b=state.background.blue,
  }
  if lastBounds then
    entry.x=lastBounds.x; entry.y=lastBounds.y
    entry.w=lastBounds.width; entry.h=lastBounds.height
  end
  prefs[PREF_KEY] = entry
  pcall(function()
    local path = app.fs.joinPath(app.fs.userConfigPath, "paperdoll_windows.json")
    if json and json.encode then
      local file = io.open(path, "w")
      if file then file:write(json.encode(prefs)); file:close() end
    end
  end)
end

function F.spriteAlive(sprite)
  if not sprite then return false end
  local ok, found = pcall(function()
    for _, item in ipairs(app.sprites) do
      if item == sprite then return true end
    end
    return false
  end)
  return ok and found
end

function F.frameDuration(perspective, ordinal)
  local frame = state.sprite.frames[perspective.from + ordinal - 1]
  local seconds = frame and frame.duration or 0.1
  if type(seconds) ~= "number" or seconds <= 0 then seconds = 0.1 end
  return math.max(1, math.floor(seconds * 1000 + 0.5))
end

local function rangeOrder(firstOrd, lastOrd, aniDir, forcePing)
  local seq = {}
  local backwards = aniDir == AniDir.REVERSE or
    (AniDir.PING_PONG_REVERSE ~= nil and aniDir == AniDir.PING_PONG_REVERSE)
  local ping = forcePing or aniDir == AniDir.PING_PONG or
    (AniDir.PING_PONG_REVERSE ~= nil and aniDir == AniDir.PING_PONG_REVERSE)
  if backwards then
    for i = lastOrd, firstOrd, -1 do seq[#seq + 1] = i end
    if ping then for i = firstOrd + 1, lastOrd - 1 do seq[#seq + 1] = i end end
  else
    for i = firstOrd, lastOrd do seq[#seq + 1] = i end
    if ping then for i = lastOrd - 1, firstOrd + 1, -1 do seq[#seq + 1] = i end end
  end
  return seq
end

function F.frameOrder(p)
  if not p or p.length <= 0 then return {} end
  if not p.subtags or #p.subtags == 0 then
    return rangeOrder(1, p.length, p.aniDir, state.parallelPingPong)
  end
  -- Reproduce la perspectiva respetando subetiquetas internas (su direccion y repeticiones).
  local base = {}
  local subIdx = 1
  local ord = 1
  while ord <= p.length do
    while subIdx <= #p.subtags and (p.subtags[subIdx].to - p.from + 1) < ord do
      subIdx = subIdx + 1
    end
    local sub = p.subtags[subIdx]
    local subStart = sub and math.max(1, sub.from - p.from + 1) or nil
    local subEnd = sub and math.min(p.length, sub.to - p.from + 1) or nil
    if sub and subStart == ord and subEnd >= subStart then
      local subSeq = rangeOrder(subStart, subEnd, sub.aniDir, false)
      local reps = (sub.repeats and sub.repeats > 0) and math.min(sub.repeats, 50) or 1
      for _ = 1, reps do
        for _, v in ipairs(subSeq) do base[#base + 1] = v end
      end
      ord = subEnd + 1
      subIdx = subIdx + 1
    else
      base[#base + 1] = ord
      ord = ord + 1
    end
  end
  local backwards = p.aniDir == AniDir.REVERSE or
    (AniDir.PING_PONG_REVERSE ~= nil and p.aniDir == AniDir.PING_PONG_REVERSE)
  local ping = state.parallelPingPong or p.aniDir == AniDir.PING_PONG or
    (AniDir.PING_PONG_REVERSE ~= nil and p.aniDir == AniDir.PING_PONG_REVERSE)
  local order = {}
  if backwards then
    for i = #base, 1, -1 do order[#order + 1] = base[i] end
    if ping then for i = 2, #base - 1 do order[#order + 1] = base[i] end end
  else
    for i = 1, #base do order[#order + 1] = base[i] end
    if ping then for i = #base - 1, 2, -1 do order[#order + 1] = base[i] end end
  end
  return order
end

local function gcd(a, b)
  while b ~= 0 do a, b = b, a % b end
  return a
end

-- The parallel mode advances all tag timelines from the same instant. Different
-- durations remain visible in the comparison. When the common loop is practical
-- use it, so the exported GIF also closes its cycle cleanly.
function F.makeParallelScenes(perspectives, singleCycle)
  local tracks = {}
  local longest, common, limit = 1, 1, 30000
  for i, perspective in ipairs(perspectives) do
    local order = F.frameOrder(perspective)
    local durations, cycle, neighbors = {}, 0, {}
    for j, ordinal in ipairs(order) do
      -- Cada direccion tiene su propio ritmo, sentido y subtags.
      if #order > 1 then
        neighbors[j] = {order[(j-2) % #order + 1], order[j % #order + 1]}
      end
      durations[j] = F.frameDuration(perspective, ordinal)
      cycle = cycle + durations[j]
    end
    if #order > 0 then
      tracks[#tracks+1] = {slot=i, order=order, neighbors=neighbors, durations=durations, cycle=cycle, index=1, remaining=durations[1]}
      longest = math.max(longest, cycle)
    end
  end
  local horizon = longest
  local warning = nil
  if not singleCycle then
    limit = math.max(limit, longest)
    for _, track in ipairs(tracks) do
      common = common / gcd(common, track.cycle) * track.cycle
      if common > limit then break end
    end
    horizon = common <= limit and common or longest
    local estimated = 0
    for _, track in ipairs(tracks) do
      estimated = estimated + #track.order * math.ceil(horizon / track.cycle)
    end
    if estimated > 5000 then horizon = longest end
    warning = horizon ~= common and "Ciclos de distinta duracion; se repite el ciclo mas largo." or nil
  end
  local scenes, elapsed = {}, 0
  while #tracks > 0 and elapsed < horizon do
    local duration, indices, neighbors = horizon - elapsed, {}, {}
    for i=1,#perspectives do indices[i] = false end
    for _, track in ipairs(tracks) do
      indices[track.slot] = track.order[track.index]
      neighbors[track.slot] = track.neighbors[track.index]
      duration = math.min(duration, track.remaining)
    end
    scenes[#scenes+1] = {indices=indices, neighbors=neighbors, duration=duration/1000, time=elapsed}
    elapsed = elapsed + duration
    for _, track in ipairs(tracks) do
      track.remaining = track.remaining - duration
      if track.remaining <= 0 then
        track.index = track.index % #track.order + 1
        track.remaining = track.durations[track.index]
      end
    end
  end
  return scenes, warning
end

-- Giro horario de una pose: la direccion cambia, el indice relativo no.
local rotationRank = {N=1, NE=2, E=3, SE=4, S=5, SW=6, W=7, NW=8}

function F.groupRepeatCount(grp)
  if not grp then return 1 end
  local custom = state.allRepeats and state.allRepeats[grp.name]
  if type(custom) == "number" then
    return math.max(0, math.min(50, math.floor(custom + 0.5)))
  end
  if state.defaultAllRepeats and state.defaultAllRepeats > 0 then
    return math.max(1, math.min(50, state.defaultAllRepeats))
  end
  return (grp.repeats and grp.repeats > 0) and math.min(grp.repeats, 50) or 1
end

function F.makeRotationScenes()
  local scenes = {}
  for _, entry in ipairs(state.playlist) do
    local reps = (state.group and state.group.all) and F.groupRepeatCount(entry.group) or 1
    if reps > 0 then
      local ordered = {}
      for i, p in ipairs(entry.perspectives) do
        if not p.absent then ordered[#ordered+1] = {perspective=p, order=i} end
      end
      table.sort(ordered,function(a,b)
        local first = rotationRank[a.perspective.direction] or 9
        local second = rotationRank[b.perspective.direction] or 9
        if first ~= second then return first < second end
        return a.order < b.order
      end)
      local firstScene = #scenes+1
      -- Vecinas del mismo tag, independientes del sentido de reproduccion.
      local bounce = not state.mirror and state.rotationPingPong
      for i, item in ipairs(ordered) do
        local prev = ordered[i-1] or (not bounce and ordered[#ordered])
        local following = ordered[i+1] or (not bounce and ordered[1])
        local p = item.perspective
        scenes[#scenes+1] = {
          prevView=prev and prev.perspective, nextView=following and following.perspective,
          perspective=p, ordinal=state.pose <= p.length and state.pose or false,
          duration=ROTATION_INTERVAL, groupName=entry.group.name,
        }
      end
      -- El ping-pong completa el ciclo de cada tag antes de pasar al siguiente.
      if bounce then
        for i = #scenes-1, firstScene+1, -1 do
          scenes[#scenes+1] = scenes[i]
        end
      end
      if reps > 1 then
        local lastScene = #scenes
        for _ = 2, reps do
          for i = firstScene, lastScene do
            scenes[#scenes+1] = scenes[i]
          end
        end
      end
    end
  end
  return scenes
end

function F.currentScene()
  if state.mode == MODE_POSE then return state.rotationScenes[state.rotationIndex] end
  return state.scenes[state.scene]
end

function F.resetPlayback()
  state.scene, state.rotationIndex, state.elapsed, state.clock = 1, 1, 0, os.clock()
end

function F.setPose(pose)
  local selected = math.max(1, math.min(state.maxPose, pose))
  if selected ~= state.pose then
    state.pose = selected
    state.rotationScenes = F.makeRotationScenes()
    state.rotationIndex = math.max(1, math.min(state.rotationIndex, #state.rotationScenes))
    state.elapsed, state.clock = 0, os.clock()
  end
end

function F.animationOptions()
  local options = {}
  if #state.groups > 0 then options[1] = ALL_GROUP.label end
  for _, group in ipairs(state.groups) do options[#options+1] = group.label end
  if #options == 0 then options[1] = NO_GROUP end
  return options
end

function F.updateWidgets(preserveBounds)
  if not dlg then return end
  local keepBounds
  if preserveBounds then
    pcall(function() keepBounds = dlg.bounds end)
  end
  updating = true
  local show = state.showOptions == true
  local isPose = state.mode == MODE_POSE
  local isPar = state.mode == MODE_PARALLEL
  local all = state.group and state.group.all
  local ppSelected = state.rotationPingPong
  if isPar then ppSelected = state.parallelPingPong end
  dlg:modify{id="mirror", visible=show, label=tr("Opciones", "Options"), text=tr("Espejo", "Mirror")}
  dlg:modify{
    id="pingpong", visible=show,
    enabled=isPar or (isPose and not state.mirror),
    selected=ppSelected,
  }
  dlg:modify{id="fixedCenter", visible=show and isPar, text=tr("Centro fijo", "Fixed center"),
    enabled=not all, selected=all or state.fixedCenter}
  dlg:modify{id="transparent", visible=show, text=tr("Transparente", "Transparent")}
  dlg:modify{id="optionsActions", visible=show}
  dlg:modify{id="speedSlider", visible=show, label=tr("Velocidad %", "Speed %")}
  dlg:modify{id="spacingSlider", visible=show and isPar, label=tr("Separacion %", "Spacing %")}
  dlg:modify{id="roundnessSlider", visible=show and isPar, label=tr("Redondez %", "Roundness %")}
  dlg:modify{id="optionsFooter", visible=show}
  updating = false
  if keepBounds then
    pcall(function() dlg.bounds = keepBounds end)
  end
end

local cropMenuDlg = nil

function F.closeCropMenu()
  if cropMenuDlg then
    local m = cropMenuDlg
    cropMenuDlg = nil
    pcall(function() m:close() end)
  end
end

function F.openCropMenu()
  if cropMenuDlg then
    F.closeCropMenu()
    return
  end
  local pop
  local activeCropCommit = nil
  local function allValue()
    if state.crop.l == state.crop.r and state.crop.l == state.crop.t and state.crop.l == state.crop.b then
      return state.crop.l
    end
    return 0
  end
  pop = Dialog{
    title=tr("Margen (px)", "Margin (px)"),
    onclose=function()
      if activeCropCommit then activeCropCommit() end
      if cropMenuDlg == pop then cropMenuDlg = nil end
      F.repaint()
    end,
  }
  local function addCropRow(id, label, getFn, setFn)
    local boxW, gap = 42, 4
    local dragging, editing, editBuf, replaceOnType = false, false, "", false
    local lastW = 190
    local function commitEdit()
      if not editing then return end
      editing = false
      if activeCropCommit == commitEdit then activeCropCommit = nil end
      local v = tonumber(editBuf)
      if v then
        v = math.max(-200, math.min(200, math.floor(v + 0.5)))
        setFn(v)
      end
      if pop then pop:repaint() end
    end
    local function valueFromX(x)
      local sliderW = math.max(10, lastW - boxW - gap)
      local t = math.max(0, math.min(1, x / sliderW))
      return math.floor(-80 + t * 160 + 0.5)
    end
    pop:canvas{
      id=id, label=label, width=190, height=18, hexpand=true, vexpand=false, focus=true,
      onpaint=function(ev)
        local gc = ev.context
        local w, h = gc.width, gc.height
        lastW = w
        local sliderW = math.max(10, w - boxW - gap)
        local boxX = sliderW + gap
        local val = getFn()
        gc.color = PAL.surface
        gc:fillRect(Rectangle(0, 0, sliderW, h))
        local zeroX = math.floor(sliderW / 2)
        local t = math.max(0, math.min(1, (val + 80) / 160))
        local vx = math.floor(1 + (sliderW - 2) * t + 0.5)
        local fx1, fx2 = math.min(zeroX, vx), math.max(zeroX, vx)
        if fx2 > fx1 then
          gc.color = dragging and PAL.active or PAL.button
          gc:fillRect(Rectangle(fx1, 1, fx2 - fx1, h - 2))
        end
        gc.color = PAL.dim
        gc:fillRect(Rectangle(zeroX, 1, 1, h - 2))
        gc.color = PAL.line
        gc:strokeRect(Rectangle(0, 0, sliderW, h))
        gc.color = Color{r=26, g=26, b=26}
        gc:fillRect(Rectangle(boxX, 0, boxW, h))
        gc.color = editing and PAL.active or PAL.line
        gc:strokeRect(Rectangle(boxX, 0, boxW, h))
        local txt = editing and (editBuf .. "|") or tostring(val)
        local sz = gc:measureText(txt)
        gc.color = PAL.text
        gc:fillText(txt, boxX + math.max(3, math.floor((boxW - sz.width) / 2)), math.floor((h - sz.height) / 2))
      end,
      onmousedown=function(ev)
        if activeCropCommit and activeCropCommit ~= commitEdit then activeCropCommit() end
        local sliderW = math.max(10, lastW - boxW - gap)
        if ev.x >= sliderW + gap then
          editing = true
          editBuf = tostring(getFn())
          replaceOnType = true
          activeCropCommit = commitEdit
          pop:repaint()
        else
          if editing then commitEdit() end
          dragging = true
          setFn(valueFromX(ev.x))
          pop:repaint()
        end
      end,
      onmousemove=function(ev)
        if dragging then
          setFn(valueFromX(ev.x))
          pop:repaint()
        end
      end,
      onmouseup=function() dragging = false end,
      onwheel=function(ev)
        if editing then commitEdit() end
        local d = (ev.deltaY or 0) < 0 and 1 or -1
        local step = ev.shiftKey and 5 or 1
        setFn(math.max(-200, math.min(200, getFn() + d * step)))
        pop:repaint()
      end,
      onkeydown=function(ev)
        if not editing then return end
        if ev.code == "Enter" or ev.code == "NumpadEnter" then
          commitEdit()
        elseif ev.code == "Escape" then
          editing = false
          if activeCropCommit == commitEdit then activeCropCommit = nil end
          pop:repaint()
        elseif ev.code == "Backspace" then
          if replaceOnType then editBuf = "" else editBuf = editBuf:sub(1, -2) end
          replaceOnType = false
          pop:repaint()
        elseif ev.code == "Minus" or ev.code == "NumpadSubtract" or ev.key == "-" then
          if replaceOnType then
            editBuf = "-"
            replaceOnType = false
          elseif editBuf == "" then
            editBuf = "-"
          elseif editBuf:sub(1, 1) == "-" then
            editBuf = editBuf:sub(2)
          else
            editBuf = "-" .. editBuf
          end
          pop:repaint()
        else
          local digit = ev.code and (ev.code:match("^Digit(%d)$") or ev.code:match("^Numpad(%d)$"))
          if not digit and type(ev.key) == "string" and ev.key:match("^%d$") then digit = ev.key end
          if digit then
            if replaceOnType then
              editBuf = digit
              replaceOnType = false
            elseif #editBuf < 4 then
              editBuf = editBuf .. digit
            end
            pop:repaint()
          else
            return
          end
        end
        pcall(function() ev:stopPropagation() end)
      end,
    }
  end
  local function applyCrop()
    F.updateRingLayout()
    boundsDirty = 2
  end
  addCropRow("call", "Todas", allValue, function(v) state.crop = {l=v, r=v, t=v, b=v}; applyCrop() end)
  addCropRow("cl", "Izquierda", function() return state.crop.l end, function(v) state.crop.l = v; applyCrop() end)
  addCropRow("cr", "Derecha",   function() return state.crop.r end, function(v) state.crop.r = v; applyCrop() end)
  addCropRow("ct", "Arriba",    function() return state.crop.t end, function(v) state.crop.t = v; applyCrop() end)
  addCropRow("cb", "Abajo",     function() return state.crop.b end, function(v) state.crop.b = v; applyCrop() end)
  pop:button{
    id="reset", text="Reset (0)",
    onclick=function()
      if activeCropCommit then activeCropCommit() end
      state.crop = {l=0, r=0, t=0, b=0}
      F.updateRingLayout()
      F.savePrefs()
      pop:repaint()
    end,
  }
  pop:button{id="done", text=tr("Listo", "Done"), onclick=function() if activeCropCommit then activeCropCommit() end; F.savePrefs(); F.closeCropMenu() end}
  cropMenuDlg = pop
  local okBounds, db = pcall(function() return dlg.bounds end)
  if okBounds and db then
    pop:show{wait=false, autoscrollbars=false, bounds=Rectangle(db.x + math.max(10, db.width - 280), db.y + 64, 270, 198)}
  else
    pop:show{wait=false, autoscrollbars=false}
  end
end

local reflectionMenuDlg = nil

function F.closeReflectionMenu()
  if reflectionMenuDlg then
    local m = reflectionMenuDlg
    reflectionMenuDlg = nil
    pcall(function() m:close() end)
  end
end

function F.openReflectionMenu()
  if reflectionMenuDlg then
    F.closeReflectionMenu()
    return
  end
  local pop
  pop = Dialog{
    title=tr("Opacidad del reflejo", "Reflection opacity"),
    onclose=function()
      if reflectionMenuDlg == pop then reflectionMenuDlg = nil end
      F.repaint()
    end,
  }
  pop:slider{
    id="op", label=tr("Opacidad %", "Opacity %"), min=5, max=95, value=state.reflectionOpacity,
    onchange=function()
      local v = tonumber(pop.data.op) or 10
      state.reflectionOpacity = math.max(5, math.min(95, math.floor(v + 0.5)))
      if not state.reflection then
        state.reflection = true
        F.updateRingLayout()
      else
        F.repaint()
      end
      boundsDirty = 2
    end,
  }
  pop:button{id="close", text=tr("Listo", "Done"), onclick=function() F.closeReflectionMenu() end}
  reflectionMenuDlg = pop
  local okBounds, db = pcall(function() return dlg.bounds end)
  if okBounds and db then
    pop:show{wait=false, autoscrollbars=false, bounds=Rectangle(db.x + math.max(10, db.width - 250), db.y + 88, 240, 86)}
  else
    pop:show{wait=false, autoscrollbars=false}
  end
end

local onionMenuDlg = nil
local onionColors = {
  red={255,57,64}, blue={45,144,255},
  lilac={195,130,255}, yellow={255,214,45},
}

function F.onionKeys()
  if state.mode == MODE_POSE and state.onionAngles then return "lilac","yellow" end
  return "red","blue"
end

function F.onionColor(key)
  local rgb=onionColors[key]
  return Color{r=rgb[1],g=rgb[2],b=rgb[3]}
end

function F.closeOnionMenu()
  local menu=onionMenuDlg
  onionMenuDlg=nil
  if menu then pcall(function() menu:close() end) end
end

function F.openOnionMenu()
  if onionMenuDlg then F.closeOnionMenu(); return end
  F.closeAnimationMenu()
  F.closeCropMenu()
  F.closeReflectionMenu()
  F.closeRepeatsMenu()
  local pop
  pop=Dialog{
    title=tr("Piel de cebolla - Vista previa","Onion skin - Preview"),
    onclose=function()
      if onionMenuDlg==pop then onionMenuDlg=nil end
      F.repaint()
    end,
  }
  local function syncSides()
    state.onionPrev=pop.data.prev == true
    state.onionNext=pop.data.following == true
    state.onion=state.onionPrev or state.onionNext
    boundsDirty=2
    F.repaint()
  end
  local function previousLabel()
    return state.mode == MODE_POSE and state.onionAngles and tr("Anterior (lila)","Previous (lilac)")
      or tr("Anterior (rojo)","Previous (red)")
  end
  local function nextLabel()
    return state.mode == MODE_POSE and state.onionAngles and tr("Siguiente (amarillo)","Next (yellow)")
      or tr("Siguiente (azul)","Next (blue)")
  end
  if state.mode == MODE_POSE then
    pop:check{
      id="angles",text=tr("Perspectivas (mismo frame)","Directions (same frame)"),
      selected=state.onionAngles,onclick=function()
        state.onionAngles=pop.data.angles == true
        if not (state.onionPrev or state.onionNext) then
          state.onionPrev,state.onionNext=true,true
        end
        state.onion=true
        pop:modify{id="prev",text=previousLabel(),selected=state.onionPrev}
        pop:modify{id="following",text=nextLabel(),selected=state.onionNext}
        boundsDirty=2
        F.repaint()
      end,
    }
    pop:newrow()
  end
  pop:check{id="prev",text=previousLabel(),selected=state.onion and state.onionPrev,onclick=syncSides}
  pop:newrow()
  pop:check{id="following",text=nextLabel(),selected=state.onion and state.onionNext,onclick=syncSides}
  pop:newrow()
  pop:slider{
    id="alpha",label=tr("Opacidad %","Opacity %"),min=5,max=95,value=state.onionOpacity,
    onchange=function()
      state.onionOpacity=math.max(5,math.min(95,math.floor((tonumber(pop.data.alpha) or 40)+0.5)))
      boundsDirty=2
      F.repaint()
    end,
  }
  pop:button{id="done",text=tr("Listo","Done"),onclick=F.closeOnionMenu}
  onionMenuDlg=pop
  local ok,b=pcall(function() return dlg.bounds end)
  if ok and b then
    pop:show{wait=false,autoscrollbars=false,bounds=Rectangle(b.x+math.max(4,b.width-315),b.y+48,252,state.mode == MODE_POSE and 155 or 125)}
  else
    pop:show{wait=false,autoscrollbars=false}
  end
end

function F.pickBackgroundColor()
  local original = Color{r=state.background.red, g=state.background.green, b=state.background.blue, a=255}
  local cp = Dialog{title=tr("Color de fondo", "Background color")}
  cp:color{
    id="c", label=tr("Fondo", "BG"), color=original,
    onchange=function()
      local c = cp.data.c
      if c then state.background = Color{r=c.red, g=c.green, b=c.blue, a=255} end
      F.repaint()
    end,
  }
  cp:button{id="ok", text=tr("Aceptar", "OK")}
  cp:button{id="cancel", text=tr("Cancelar", "Cancel")}
  cp:show{wait=true}
  if cp.data.ok then
    state.background = cp.data.c
    boundsDirty = 2
  else
    state.background = original
  end
  F.repaint()
end

function F.toggleOptions()
  if updating or not dlg then return end
  state.showOptions = not state.showOptions
  F.updateWidgets(true)
  boundsDirty = 2
  F.repaint()
end

function F.activePose()
  local frame = app.activeFrame
  if not frame or frame.sprite ~= state.sprite then return nil end
  local number = frame.frameNumber
  for _, entry in ipairs(state.playlist) do
    for _, perspective in ipairs(entry.perspectives) do
      if not perspective.absent and not perspective.mirrored and number >= perspective.from and number <= perspective.to then
        return number - perspective.from + 1
      end
    end
  end
  return nil
end

function F.activeRotationIndex(frameNumber)
  if not frameNumber then return nil end
  for i, scene in ipairs(state.rotationScenes) do
    local p = scene.perspective
    if p and not p.absent and not p.mirrored and frameNumber >= p.from and frameNumber <= p.to then
      return i
    end
  end
  return nil
end

function F.stableGroupsKey()
  if not (state.group and state.group.all) then return "__all__" end
  local parts = {}
  for _, g in ipairs(state.groups) do
    if F.groupRepeatCount(g) > 0 then parts[#parts+1] = g.key end
  end
  return table.concat(parts, "|")
end

function F.stableResources()
  local activeKey = F.stableGroupsKey()
  local cropKey = string.format("%d,%d,%d,%d", state.crop.l, state.crop.r, state.crop.t, state.crop.b)
  if state.stable and state.stable.mirror == state.mirror and state.stable.activeKey == activeKey then
    if state.stable.ringSpacing ~= state.ringSpacing
        or state.stable.ringRoundness ~= state.ringRoundness
        or state.stable.reflection ~= state.reflection
        or state.stable.cropKey ~= cropKey then
      state.stable.ringSpacing = state.ringSpacing
      state.stable.ringRoundness = state.ringRoundness
      state.stable.reflection = state.reflection
      state.stable.cropKey = cropKey
      state.stable.layout = Render.ringLayout(
        state.stable.model, state.stable.firstPerspectives, 1, state.stable.bounds,
        state.ringSpacing, state.ringRoundness, state.reflection, state.crop)
    end
    return state.stable
  end
  local slots, aligned = M.stableSlots(state.groups,state.mirror)
  local flat = {}
  local isAll = state.group and state.group.all
  for _, group in ipairs(state.groups) do
    if not isAll or F.groupRepeatCount(group) > 0 then
      for _, p in ipairs(aligned[group.key]) do
        if not p.absent then flat[#flat+1] = p end
      end
    end
  end
  if #flat == 0 then
    for _, group in ipairs(state.groups) do
      for _, p in ipairs(aligned[group.key]) do
        if not p.absent then flat[#flat+1] = p end
      end
    end
  end
  local model = Render.new(state.sprite,flat,true)
  local bounds = Render.directionBounds(model,flat)
  local first = state.groups[1]
  local firstPerspectives = first and aligned[first.key] or slots
  local layout = Render.ringLayout(model,firstPerspectives,1,bounds,state.ringSpacing,state.ringRoundness,state.reflection,state.crop)
  state.stable={
    mirror=state.mirror, activeKey=activeKey,
    ringSpacing=state.ringSpacing, ringRoundness=state.ringRoundness,
    reflection=state.reflection, cropKey=cropKey,
    slots=slots, aligned=aligned, model=model, bounds=bounds,
    firstPerspectives=firstPerspectives, layout=layout,
  }
  return state.stable
end

function F.updateRingLayout()
  if not state.model then return end
  if state.fixedCenter or (state.group and state.group.all) then
    local stable = F.stableResources()
    state.layout = stable.layout
  else
    state.layout = Render.ringLayout(state.model, state.perspectives, 1, nil, state.ringSpacing, state.ringRoundness, state.reflection, state.crop)
  end
  F.repaint()
end

function F.loadGroup(group, preserve)
  state.group = group
  state.model, state.layout = nil, nil
  state.error, state.warning = nil, nil
  state.perspectives, state.scenes, state.rotationScenes, state.playlist = {}, {}, {}, {}
  state.maxPose = 1
  state.hover = nil
  state.zoomDrag = nil
  if not preserve and not state.fixedCenter and not (group and group.all) then
    state.viewPan[MODE_POSE] = {x=0,y=0}
    state.viewPan[MODE_PARALLEL] = {x=0,y=0}
  end
  if not group then
    state.pose = 1
    F.resetPlayback()
    F.updateWidgets(true)
    F.repaint()
    return
  end
  local step = "Preparar perspectivas"
  local ok, err = pcall(function()
    if state.fixedCenter or group.all then
      step = "Calcular centro fijo"
      local stable = F.stableResources()
      state.model,state.layout = stable.model,stable.layout
      local selected = group.all and state.groups or {group}
      for _, item in ipairs(selected) do
        state.playlist[#state.playlist+1] = {group=item,perspectives=stable.aligned[item.key]}
      end
    else
      local perspectives=M.makePerspectives(group,state.mirror)
      step = "Medir fotogramas"
      state.model=Render.new(state.sprite,perspectives)
      step = "Distribuir perspectivas"
      state.layout=Render.ringLayout(state.model,perspectives,1,nil,state.ringSpacing,state.ringRoundness,state.reflection,state.crop)
      state.playlist[1]={group=group,perspectives=perspectives}
    end
    step = "Montar secuencia"
    state.perspectives=state.playlist[1] and state.playlist[1].perspectives or {}
    for _,entry in ipairs(state.playlist) do
      for _,perspective in ipairs(entry.perspectives) do
        state.maxPose=math.max(state.maxPose,perspective.length)
      end
    end
    local prevScene, prevRot = state.scene, state.rotationIndex
    state.pose=preserve and math.min(state.pose,state.maxPose) or (F.activePose() or 1)
    F.resetPlayback()
    state.rotationScenes=F.makeRotationScenes()
    for _, entry in ipairs(state.playlist) do
      local reps = group.all and F.groupRepeatCount(entry.group) or 1
      if reps > 0 then
        local scenes, warning = F.makeParallelScenes(entry.perspectives, group.all)
        for _ = 1, reps do
          for _, scene in ipairs(scenes) do
            scene.perspectives=entry.perspectives
            scene.groupName=entry.group.name
            state.scenes[#state.scenes+1]=scene
          end
        end
        if warning then state.warning=warning end
      end
    end
    if preserve then
      if #state.scenes > 0 then state.scene = math.max(1, math.min(prevScene, #state.scenes)) end
      if #state.rotationScenes > 0 then state.rotationIndex = math.max(1, math.min(prevRot, #state.rotationScenes)) end
    end
  end)
  if ok then
    state.loadRetries = 0
  else
    state.model, state.layout, state.stable = nil, nil, nil
    state.scenes, state.rotationScenes, state.playlist = {}, {}, {}
    -- Un fallo transitorio sin evento posterior dejaba el visor en blanco.
    local retries = state.loadRetries or 0
    if not exporting and retries < 3 and F.spriteAlive(state.sprite) then
      state.loadRetries = retries + 1
      state.dirtyAt = os.clock() + 0.2 * state.loadRetries
      state.error = tr("Actualizando vista...", "Refreshing preview...")
    else
      local detail = type(err) == "string" and err ~= "" and err ~= "false" and err
      state.error = step .. " - " .. (detail or tr("Pulsa Ref para reintentar.", "Press Ref to retry."))
    end
  end
  F.updateWidgets(true)
  F.repaint()
end

function F.rebuildGroups(preserve)
  local previous = preserve and state.group and state.group.key or nil
  state.groups = {}
  state.stable = nil
  if not F.spriteAlive(state.sprite) then
    F.loadGroup(nil, false)
    return
  end
  state.groups = M.buildGroups(state.sprite)
  local chosen
  if previous == ALL_GROUP.key and #state.groups > 0 then chosen = ALL_GROUP end
  if previous and not chosen then
    for _, group in ipairs(state.groups) do
      if group.key == previous then chosen = group; break end
    end
  end
  if not chosen then
    local frame = app.activeFrame
    chosen = M.findGroup(state.groups, frame and frame.frameNumber, previous)
  end
  F.loadGroup(chosen, preserve and chosen and chosen.key == previous)
end

function F.refreshSprites()
  state.dirtyAt = nil
  if app.activeSprite ~= state.sprite then
    F.bindSprite(app.activeSprite)
    return
  end
  if not F.spriteAlive(state.sprite) then
    F.loadGroup(nil, false)
    return
  end
  local prevElapsed = state.elapsed
  local prevScene = state.scene
  local prevRot = state.rotationIndex
  local prevGroupKey = state.group and state.group.key or nil
  F.rebuildGroups(true)
  if state.group and state.group.key == prevGroupKey then
    state.elapsed = prevElapsed
    state.clock = os.clock()
    if #state.scenes > 0 then
      state.scene = math.max(1, math.min(prevScene, #state.scenes))
    end
    if #state.rotationScenes > 0 then
      state.rotationIndex = math.max(1, math.min(prevRot, #state.rotationScenes))
    end
    F.repaint()
  end
end

function F.detachSprite()
  if spriteListener and F.spriteAlive(state.sprite) then
    pcall(function() state.sprite.events:off(spriteListener) end)
  end
  spriteListener = nil
end

function F.bindSprite(sprite)
  F.detachSprite()
  state.loadRetries = 0
  state.selectionPaused = false
  state.sprite, state.group, state.dirtyAt = sprite, nil, nil
  state.viewPan[MODE_POSE]={x=0,y=0}
  state.viewPan[MODE_PARALLEL]={x=0,y=0}
  local frame = app.activeFrame
  state.lastFrameNum = frame and frame.frameNumber or nil
  F.rebuildGroups(false)
  if F.spriteAlive(sprite) then
    pcall(function()
      spriteListener = sprite.events:on("change", function()
        if not closing and not exporting and not renderingWithoutBg then
          state.loadRetries = 0
          -- Agrupar la rafaga de cambios al mover una seleccion.
          state.dirtyAt = os.clock() + 0.30
        end
      end)
    end)
  end
end

function F.activeParallelScene(frameNumber)
  if not frameNumber then return nil end
  for scIdx, scene in ipairs(state.scenes) do
    local perspectives = scene.perspectives or state.perspectives
    if scene.indices and perspectives then
      for i, p in ipairs(perspectives) do
        if not p.absent and not p.mirrored and frameNumber >= p.from and frameNumber <= p.to then
          if scene.indices[i] == frameNumber - p.from + 1 then
            return scIdx
          end
        end
      end
    end
  end
  return nil
end

function F.siteChanged()
  if closing or exporting or renderingWithoutBg then return end
  if app.activeSprite ~= state.sprite then
    F.bindSprite(app.activeSprite)
    return
  end
  local frame = app.activeFrame
  local number = frame and frame.frameNumber or nil
  if number ~= state.lastFrameNum then
    state.lastFrameNum = number
    if number and not (state.group and state.group.all) then
      local detected = M.findGroup(state.groups, number, state.group and state.group.key or nil)
      if detected and (not state.group or detected.key ~= state.group.key) then
        F.loadGroup(detected, false)
        if state.mode == MODE_POSE then
          local rot = F.activeRotationIndex(number)
          if rot then
            state.rotationIndex = rot
            state.elapsed, state.clock = 0, os.clock()
            F.repaint()
          end
        else
          local sc = F.activeParallelScene(number)
          if sc and sc ~= state.scene then
            state.scene = sc
            state.elapsed, state.clock = 0, os.clock()
            F.repaint()
          end
        end
        return
      end
    end
    if state.mode == MODE_POSE then
      local changed = false
      local pose = F.activePose()
      if pose and pose ~= state.pose then
        F.setPose(pose)
        changed = true
      end
      local rot = F.activeRotationIndex(number)
      if rot and rot ~= state.rotationIndex then
        state.rotationIndex = rot
        state.elapsed, state.clock = 0, os.clock()
        changed = true
      end
      if changed then F.repaint() end
    else
      local sc = F.activeParallelScene(number)
      if sc and sc ~= state.scene then
        state.scene = sc
        state.elapsed, state.clock = 0, os.clock()
        F.repaint()
      end
    end
  end
end

-- Solo la vista previa solicita estas guias. Las siluetas se calculan
-- a partir de la imagen RGB de cada perspectiva, ya compuesta y espejada.
function RenderModel:onionTint(p, ordinal, key)
  local src = self:get(p, ordinal)
  if not src then return nil end
  -- Las claves debiles permiten liberar las siluetas al expulsar su frame
  -- de la cache del modelo, sin conservar una segunda copia del documento.
  if not self.onionCache then self.onionCache = setmetatable({}, {__mode="k"}) end
  local entry = self.onionCache[src]
  if not entry then
    entry = {bounds=src:shrinkBounds()}
    self.onionCache[src] = entry
  end
  local b = entry.bounds
  if b.width <= 0 or b.height <= 0 then return nil end
  if not entry[key] then
    local tint = Image(src, b)
    local pc = app.pixelColor
    local r, g, blue = table.unpack(onionColors[key])
    for it in tint:pixels() do
      local a = pc.rgbaA(it())
      if a > 0 then it(pc.rgba(r, g, blue, a)) end
    end
    entry[key] = tint
  end
  return entry[key], b
end

function F.previewOnion(artwork, scene, poseX, poseY)
  local behind
  local previousKey,nextKey=F.onionKeys()
  local opacity = math.floor(state.onionOpacity*255/100+0.5)
  local function add(p, ordinal, x, y, key)
    local tint, bounds = state.model:onionTint(p, ordinal, key)
    if not tint then return end
    x,y = x+bounds.x,y+bounds.y
    local left, top = math.max(0,x), math.max(0,y)
    local right, bottom = math.min(artwork.width,x+tint.width), math.min(artwork.height,y+tint.height)
    if left>=right or top>=bottom then return end
    if not behind then
      behind = newRgbImage(artwork.width,artwork.height)
      behind:clear(0)
    end
    behind:drawImage(tint,Point(x,y),opacity,BlendMode.NORMAL)
  end
  local function neighbors(p, ordinal, x, y, step)
    if not ordinal or p.absent or p.length<=1 then return end
    local prev = step and step[1] or ((ordinal-2) % p.length + 1)
    local nextOrd = step and step[2] or (ordinal % p.length + 1)
    if state.onionPrev and prev~=ordinal then add(p,prev,x,y,previousKey) end
    -- Con dos frames, ambos vecinos son el mismo: no duplicar su opacidad.
    if state.onionNext and nextOrd~=ordinal and (not state.onionPrev or nextOrd~=prev) then
      add(p,nextOrd,x,y,nextKey)
    end
  end
  if scene.perspective then
    if state.onionAngles then
      local function angle(view, key)
        if view and view~=scene.perspective and scene.ordinal and scene.ordinal<=view.length then
          add(view,scene.ordinal,poseX,poseY,key)
        end
      end
      if state.onionPrev then angle(scene.prevView,previousKey) end
      if state.onionNext and (not state.onionPrev or scene.nextView~=scene.prevView) then
        angle(scene.nextView,nextKey)
      end
    else
      neighbors(scene.perspective,scene.ordinal,poseX,poseY)
    end
  else
    for i,p in ipairs(scene.perspectives or state.perspectives) do
      local pos=state.layout.positions[i]
      if pos then neighbors(p,scene.indices[i],pos.x,pos.y,scene.neighbors and scene.neighbors[i]) end
    end
  end
  if not behind then return end
  -- Quitar la guia bajo cualquier pixel del personaje, incluso con alfa 1.
  -- Los reflejos ya pintados quedan debajo y no participan en la mascara.
  local alpha=app.pixelColor.rgbaA
  local function protect(p,ordinal,x,y)
    local current=state.model:get(p,ordinal)
    if not current then return end
    local bounds=current:shrinkBounds()
    local left,top=math.max(bounds.x,-x),math.max(bounds.y,-y)
    local right=math.min(bounds.x+bounds.width,artwork.width-x)
    local bottom=math.min(bounds.y+bounds.height,artwork.height-y)
    if left>=right or top>=bottom then return end
    for px in current:pixels(Rectangle(left,top,right-left,bottom-top)) do
      if alpha(px())>0 then behind:drawPixel(x+px.x,y+px.y,0) end
    end
  end
  if scene.perspective then
    protect(scene.perspective,scene.ordinal,poseX,poseY)
  else
    for i,p in ipairs(scene.perspectives or state.perspectives) do
      local pos=state.layout.positions[i]
      if pos then protect(p,scene.indices[i],pos.x,pos.y) end
    end
  end
  artwork:drawImage(behind,Point(0,0),255,BlendMode.NORMAL)
end

function F.sceneImage(scene, useTransparent, previewOnly)
  local artwork
  if scene.perspective then
    -- Conserva el lienzo original y su punto de registro en todas las direcciones.
    local pose = state.model:get(scene.perspective, scene.ordinal)
    -- Ampliar solo los bordes que rebasa el arte, igual para todo el ciclo.
    local model = state.model
    local ox, oy = math.max(0, -model.x), math.max(0, -model.y)
    local outW = ox + math.max(state.sprite.width, model.x + model.width)
    local outH = oy + math.max(state.sprite.height, model.y + model.height)
    local footY = pose and reflectionFootY(state.model, scene.perspective, scene.ordinal, pose.height) or 0
    if state.reflection and pose then
      local extraBottom = math.max(6, math.min(20, math.floor(pose.height * 0.30 + 0.5)))
      local extraSides = math.max(2, math.min(12, math.floor(extraBottom * 0.60 + 0.5)))
      local extraTop = math.max(2, math.min(10, math.floor(extraBottom * 0.45 + 0.5)))
      ox, oy = ox + extraSides, oy + extraTop
      outW = outW + 2 * extraSides
      outH = math.max(outH + extraTop + extraBottom,
        oy + state.model.y + footY + extraBottom)
    end
    local cl, cr, ct, cb = state.crop.l or 0, state.crop.r or 0, state.crop.t or 0, state.crop.b or 0
    ox = ox + cl
    oy = oy + ct
    outW = math.max(8, outW + cl + cr)
    outH = math.max(8, outH + ct + cb)
    artwork = Image(outW, outH, ColorMode.RGB)
    artwork:clear(0)
    if pose then
      if state.reflection then
        local alpha = math.max(1, math.min(255, math.floor((state.reflectionOpacity or 10) * 255 / 100 + 0.5)))
        local flipped = flipImageVertical(pose)
        artwork:drawImage(flipped, Point(ox + state.model.x, oy + state.model.y + 2 * footY - pose.height - 1), alpha, BlendMode.NORMAL)
      end
      if previewOnly and state.onion then F.previewOnion(artwork,scene,ox+model.x,oy+model.y) end
      artwork:drawImage(pose, Point(ox + state.model.x, oy + state.model.y), 255, BlendMode.NORMAL)
    end
  else
    local drawGuides
    if previewOnly and state.onion then
      drawGuides=function(layer) F.previewOnion(layer,scene) end
    end
    artwork = Render.composeRing(state.model, scene.perspectives or state.perspectives, scene.indices,
      state.layout, state.reflection, state.reflectionOpacity, drawGuides)
  end
  if useTransparent then return artwork end
  local image = Image(artwork.width, artwork.height, ColorMode.RGB)
  local color = state.background
  image:clear(app.pixelColor.rgba(color.red, color.green, color.blue, 255))
  image:drawImage(artwork, Point(0, 0), 255, BlendMode.NORMAL)
  return image
end

local function blendColor(base, tint, alpha)
  if not tint then return base end
  local inv = 1 - alpha
  return Color{
    r=math.floor(base.red * inv + tint.red * alpha + 0.5),
    g=math.floor(base.green * inv + tint.green * alpha + 0.5),
    b=math.floor(base.blue * inv + tint.blue * alpha + 0.5),
    a=255,
  }
end

function F.paintAnimationRow(gc, rect, label, color, isAll, isSelected, isHover, showArrow)
  local base = isHover and Color{r=88,g=88,b=88} or PAL.button
  local fill = color and blendColor(base, color, isSelected and 0.48 or 0.32) or (isSelected and PAL.active or base)
  gc.color = fill
  gc:fillRect(rect)
  local barW = 5
  if isAll and #state.groups > 0 then
    local n = math.min(#state.groups, 4)
    local sh = math.max(1, math.floor((rect.height - 2) / n))
    for i = 1, n do
      gc.color = state.groups[i].color or PAL.active
      local y = rect.y + 1 + (i - 1) * sh
      local rh = (i == n) and (rect.y + rect.height - 1 - y) or sh
      gc:fillRect(Rectangle(rect.x + 1, y, barW, rh))
    end
  elseif color then
    gc.color = color
    gc:fillRect(Rectangle(rect.x + 1, rect.y + 1, barW, rect.height - 2))
  end
  gc.color = isSelected and PAL.text or PAL.line
  gc:strokeRect(rect)
  local textX = rect.x + barW + 6
  local rightPad = showArrow and 18 or 6
  local maxW = rect.width - (textX - rect.x) - rightPad
  local text = label or NO_GROUP
  if maxW > 0 then
    if gc:measureText(text).width > maxW then
      while #text > 1 and gc:measureText(text .. "...").width > maxW do
        text = text:sub(1, #text - 1)
      end
      text = text .. "..."
    end
    local th = gc:measureText(text).height
    gc.color = PAL.text
    gc:fillText(text, textX, rect.y + math.floor((rect.height - th) / 2))
  end
  if showArrow then
    local cx = rect.x + rect.width - 10
    local cy = rect.y + math.floor(rect.height / 2)
    gc.color = PAL.text
    gc:fillRect(Rectangle(cx - 3, cy - 2, 7, 1))
    gc:fillRect(Rectangle(cx - 2, cy - 1, 5, 1))
    gc:fillRect(Rectangle(cx - 1, cy, 3, 1))
    gc:fillRect(Rectangle(cx, cy + 1, 1, 1))
  end
end

function F.animationItems()
  local items = {}
  if #state.groups > 0 then
    items[1] = ALL_GROUP
    for _, group in ipairs(state.groups) do items[#items+1] = group end
  end
  return items
end

function F.jumpCanvasToGroup(group)
  if not group or group.all or not F.spriteAlive(state.sprite) then return end
  local targetNum = nil
  if state.perspectives then
    for _, p in ipairs(state.perspectives) do
      if not p.absent and not p.mirrored and p.from then
        targetNum = p.from
        break
      end
    end
  end
  if not targetNum and group.from then targetNum = group.from end
  if targetNum and targetNum >= 1 and targetNum <= #state.sprite.frames then
    state.lastFrameNum = targetNum
    pcall(function()
      app.activeFrame = state.sprite.frames[targetNum]
      app.refresh()
    end)
  end
end

function F.stepAnimation(delta)
  local items = F.animationItems()
  if #items == 0 then return end
  local idx = 1
  local curKey = state.group and state.group.key or nil
  for i, item in ipairs(items) do
    if item.key == curKey then idx = i; break end
  end
  idx = (idx - 1 + delta) % #items + 1
  F.loadGroup(items[idx], false)
  F.jumpCanvasToGroup(items[idx])
end

local animMenuDlg = nil

function F.closeAnimationMenu()
  if animMenuDlg then
    local m = animMenuDlg
    animMenuDlg = nil
    pcall(function() m:close() end)
  end
end

function F.openAnimationMenu()
  if animMenuDlg then
    F.closeAnimationMenu()
  F.closeReflectionMenu()
  F.closeRepeatsMenu()
  F.closeCropMenu()
    return
  end
  local items = F.animationItems()
  if #items == 0 then return end
  local rowH = 22
  local visibleRows = math.min(#items, 16)
  local listW = math.max(240, (lastBounds and (lastBounds.width - 40)) or 280)
  local listH = visibleRows * rowH + 2
  local scroll = 0
  local maxScroll = math.max(0, #items - visibleRows)
  local hoverIdx = nil
  local curKey = state.group and state.group.key or nil
  for i, item in ipairs(items) do
    if item.key == curKey then
      if i > visibleRows then scroll = math.min(maxScroll, i - visibleRows) end
      break
    end
  end
  local menu
  menu = Dialog{
    title=tr("Elegir animacion", "Choose animation"),
    onclose=function()
      if animMenuDlg == menu then animMenuDlg = nil end
      F.repaint()
    end,
  }
  menu:canvas{
    id="list", width=listW, height=listH, hexpand=true, vexpand=true, focus=true,
    onpaint=function(ev)
      local gc = ev.context
      gc.color = PAL.surface
      gc:fillRect(Rectangle(0, 0, gc.width, gc.height))
      for row = 0, visibleRows - 1 do
        local i = scroll + row + 1
        local item = items[i]
        if item then
          local rect = Rectangle(1, 1 + row * rowH, gc.width - 2, rowH - 1)
          F.paintAnimationRow(gc, rect, item.label, item.color, item.all == true,
            item.key == curKey, hoverIdx == i, false)
        end
      end
    end,
    onmousemove=function(ev)
      local row = math.floor((ev.y - 1) / rowH)
      local idx = (row >= 0 and row < visibleRows) and (scroll + row + 1) or nil
      if idx and not items[idx] then idx = nil end
      if idx ~= hoverIdx then hoverIdx = idx; menu:repaint() end
    end,
    onmouseleave=function()
      if hoverIdx ~= nil then hoverIdx = nil; menu:repaint() end
    end,
    onwheel=function(ev)
      if maxScroll == 0 then return end
      local d = (ev.deltaY or 0) > 0 and 1 or -1
      local nextScroll = math.max(0, math.min(maxScroll, scroll + d))
      if nextScroll ~= scroll then scroll = nextScroll; menu:repaint() end
    end,
    onmouseup=function(ev)
      local row = math.floor((ev.y - 1) / rowH)
      local idx = (row >= 0 and row < visibleRows) and (scroll + row + 1) or nil
      if idx and items[idx] then
        local chosen = items[idx]
        F.closeAnimationMenu()
  F.closeReflectionMenu()
  F.closeRepeatsMenu()
  F.closeCropMenu()
        if not state.group or chosen.key ~= state.group.key then
          F.loadGroup(chosen, false)
        else
          F.repaint()
        end
        F.jumpCanvasToGroup(chosen)
      end
    end,
    onkeydown=function(ev)
      if ev.code == "Escape" then
        F.closeAnimationMenu()
  F.closeReflectionMenu()
  F.closeRepeatsMenu()
  F.closeCropMenu()
        pcall(function() ev:stopPropagation() end)
      end
    end,
  }
  animMenuDlg = menu
  local okBounds, db = pcall(function() return dlg.bounds end)
  if okBounds and db then
    menu:show{wait=false, autoscrollbars=false, bounds=Rectangle(db.x + 20, db.y + 42, listW + 16, listH + 34)}
  else
    menu:show{wait=false, autoscrollbars=false}
  end
end

function F.syncCanvasFrame()
  if not F.spriteAlive(state.sprite) or app.activeSprite ~= state.sprite then return end
  local frame = app.activeFrame
  if not frame or frame.sprite ~= state.sprite then return end
  local number = frame.frameNumber
  local targetNum
  if state.mode == MODE_POSE then
    for _, entry in ipairs(state.playlist) do
      for _, p in ipairs(entry.perspectives) do
        if not p.absent and not p.mirrored and number >= p.from and number <= p.to then
          if state.pose >= 1 and state.pose <= p.length then
            targetNum = p.from + state.pose - 1
          end
          break
        end
      end
      if targetNum then break end
    end
  else
    local scene = state.scenes[state.scene]
    if scene and scene.indices then
      local perspectives = scene.perspectives or state.perspectives
      for i, p in ipairs(perspectives) do
        if not p.absent and not p.mirrored and number >= p.from and number <= p.to then
          local ordinal = scene.indices[i]
          if ordinal and ordinal >= 1 and ordinal <= p.length then
            targetNum = p.from + ordinal - 1
          end
          break
        end
      end
    end
  end
  if targetNum and targetNum ~= number and state.sprite.frames[targetNum] then
    state.lastFrameNum = targetNum
    pcall(function()
      app.activeFrame = state.sprite.frames[targetNum]
      app.refresh()
    end)
  end
end

function F.step(delta)
  if state.mode == MODE_POSE then
    if state.maxPose > 0 then
      F.setPose((state.pose - 1 + delta) % state.maxPose + 1)
    end
  elseif #state.scenes > 0 then
    state.playing = false
    state.scene = (state.scene - 1 + delta) % #state.scenes + 1
    state.elapsed, state.clock = 0, os.clock()
  end
  F.syncCanvasFrame()
  F.repaint()
end

function F.syncCanvasPerspective()
  if not F.spriteAlive(state.sprite) or app.activeSprite ~= state.sprite then return end
  local scene = state.rotationScenes[state.rotationIndex]
  local p = scene and scene.perspective
  if not p or p.absent or p.mirrored then return end
  local ordinal = state.pose
  if not ordinal or ordinal < 1 or ordinal > p.length then return end
  local targetNum = p.from + ordinal - 1
  if state.sprite.frames[targetNum] then
    state.lastFrameNum = targetNum
    pcall(function()
      app.activeFrame = state.sprite.frames[targetNum]
      app.refresh()
    end)
  end
end

function F.stepPerspective(delta)
  if state.mode ~= MODE_POSE or #state.rotationScenes == 0 then return end
  -- Conserva el estado de Play/Pausa al cambiar de perspectiva
  state.rotationIndex = (state.rotationIndex - 1 + delta) % #state.rotationScenes + 1
  state.elapsed, state.clock = 0, os.clock()
  if not state.rotationPlaying then F.syncCanvasPerspective() end
  F.repaint()
end

function F.togglePlay()
  if state.mode == MODE_POSE then
    if #state.rotationScenes == 0 then return end
    state.rotationPlaying = not state.rotationPlaying
  else
    if #state.scenes == 0 then return end
    state.playing = not state.playing
  end
  state.clock = os.clock()
  F.repaint()
end

function F.defaultWindowBounds()
  -- app.window devuelve el tamano del editor en las mismas unidades logicas
  -- que Dialog.bounds (el escalado de pantalla lo gestiona Aseprite).
  local ok, windowW, windowH = pcall(function()
    return app.window.width, app.window.height
  end)
  if not ok or type(windowW)~="number" or type(windowH)~="number"
      or windowW<330 or windowH<250 then
    windowW,windowH=960,540
  end
  local h=math.max(250,math.min(4000,math.floor(windowH)))
  local w=math.max(330,math.min(4000,math.floor(windowW),math.floor(h*1.05+0.5)))
  local maxX=math.max(0,math.floor(windowW)-w)
  return Rectangle(math.floor(maxX/2),0,w,h)
end

function F.switchMode(mode)
  if updating or mode == state.mode then return end
  F.closeOnionMenu()
  local currentBounds
  if dlg then
    pcall(function() currentBounds = dlg.bounds end)
  end
  if not currentBounds then currentBounds = lastBounds end
  state.mode = mode
  if mode == MODE_POSE then
    local pose = F.activePose()
    if pose then F.setPose(pose) end
  end
  F.resetPlayback()
  state.hover = nil
  state.zoomDrag = nil
  state.previewRect,state.stageRect,state.viewScale=nil,nil,nil
  if dlg then
    F.updateWidgets(false)
    if currentBounds then
      lastBounds = currentBounds
      boundsDirty = 2
      pcall(function() dlg.bounds = currentBounds end)
    end
  end
  F.repaint()
end

local function drawText(gc, text, x, y, width, color)
  if not text or width <= 0 then return end
  local content = text
  if gc:measureText(content).width > width then
    local length = #content
    while length > 0 and gc:measureText(content:sub(1,length) .. "..").width > width do
      length = length - 1
      while length > 0 do
        local byte = content:byte(length+1)
        if not byte or byte < 128 or byte >= 192 then break end
        length = length - 1
      end
    end
    content = content:sub(1,length) .. ".."
  end
  gc.color = color or PAL.text
  gc:fillText(content, x, y)
end

function F.drawButton(gc, id, text, rect, active)
  state.zones[id] = rect
  gc.color = active and PAL.active or PAL.button
  gc:fillRect(rect)
  gc.color = PAL.line
  gc:strokeRect(rect)
  local size = gc:measureText(text)
  drawText(gc, text, rect.x + math.max(2, math.floor((rect.width-size.width)/2)),
    rect.y + math.floor((rect.height-size.height)/2), rect.width-4)
end

function F.drawChecker(gc, rect)
  local tile = 8
  gc.color = PAL.checkerA
  gc:fillRect(rect)
  gc.color = PAL.checkerB
  for y=rect.y,rect.y+rect.height-1,tile do
    for x=rect.x,rect.x+rect.width-1,tile do
      if (math.floor((x-rect.x)/tile)+math.floor((y-rect.y)/tile))%2==0 then
        gc:fillRect(Rectangle(x,y,math.min(tile,rect.x+rect.width-x),math.min(tile,rect.y+rect.height-y)))
      end
    end
  end
end

local function drawArrow(gc, cx, cy, up)
  gc.color = PAL.text
  if up then
    gc:fillRect(Rectangle(cx, cy - 2, 1, 1))
    gc:fillRect(Rectangle(cx - 1, cy - 1, 3, 1))
    gc:fillRect(Rectangle(cx - 2, cy, 5, 1))
    gc:fillRect(Rectangle(cx - 3, cy + 1, 7, 1))
  else
    gc:fillRect(Rectangle(cx - 3, cy - 2, 7, 1))
    gc:fillRect(Rectangle(cx - 2, cy - 1, 5, 1))
    gc:fillRect(Rectangle(cx - 1, cy, 3, 1))
    gc:fillRect(Rectangle(cx, cy + 1, 1, 1))
  end
end

local function contains(x,y,r)
  return r and x>=r.x and y>=r.y and x<r.x+r.width and y<r.y+r.height
end

local repeatsMenuDlg = nil

function F.closeRepeatsMenu()
  if repeatsMenuDlg then
    local m = repeatsMenuDlg
    repeatsMenuDlg = nil
    pcall(function() m:close() end)
  end
end

function F.openRepeatsMenu()
  if repeatsMenuDlg then
    F.closeRepeatsMenu()
    return
  end
  if #state.groups == 0 then return end
  local rowH = 22
  local headerH = 26
  local visibleRows = math.min(#state.groups, 14)
  local listW = 250
  local listH = headerH + visibleRows * rowH + 4
  local scroll = 0
  local maxScroll = math.max(0, #state.groups - visibleRows)
  local popZones = {}
  local function applyAndReload()
    F.savePrefs()
    if state.group and state.group.all then
      F.loadGroup(ALL_GROUP, true)
    else
      F.repaint()
    end
    if repeatsMenuDlg then repeatsMenuDlg:repaint() end
  end
  local pop
  pop = Dialog{
    title=tr("Repeticiones (Todas)", "Repeats (All)"),
    onclose=function()
      if repeatsMenuDlg == pop then repeatsMenuDlg = nil end
      F.repaint()
    end,
  }
  pop:canvas{
    id="repList", width=listW, height=listH, hexpand=true, vexpand=true, focus=true,
    onpaint=function(ev)
      local gc = ev.context
      local w, h = gc.width, gc.height
      popZones = {rows={}}
      gc.color = PAL.surface
      gc:fillRect(Rectangle(0, 0, w, h))
      -- Cabecera: Por defecto (Tag / 1x..20x) + Aplicar
      gc.color = PAL.bar
      gc:fillRect(Rectangle(0, 0, w, headerH))
      gc.color = PAL.text
      gc:fillText("Por defecto:", 6, 7)
      local defMinus = Rectangle(w - 134, 4, 20, 18)
      local defVal = Rectangle(w - 112, 4, 34, 18)
      local defPlus = Rectangle(w - 76, 4, 20, 18)
      local defReset = Rectangle(w - 52, 4, 48, 18)
      popZones.defMinus, popZones.defPlus, popZones.defReset = defMinus, defPlus, defReset
      local function miniBtn(r, txt, active)
        gc.color = active and PAL.active or PAL.button
        gc:fillRect(r)
        gc.color = PAL.line
        gc:strokeRect(r)
        local sz = gc:measureText(txt)
        gc.color = PAL.text
        gc:fillText(txt, r.x + math.floor((r.width - sz.width) / 2), r.y + math.floor((r.height - sz.height) / 2))
      end
      miniBtn(defMinus, "-", false)
      local defTxt = state.defaultAllRepeats == 0 and "Tag" or (tostring(state.defaultAllRepeats) .. "x")
      miniBtn(defVal, defTxt, state.defaultAllRepeats > 0)
      miniBtn(defPlus, "+", false)
      miniBtn(defReset, "Reset", false)
      -- Filas individuales por animacion
      for row = 0, visibleRows - 1 do
        local i = scroll + row + 1
        local grp = state.groups[i]
        if grp then
          local y = headerH + 2 + row * rowH
          local rect = Rectangle(2, y, w - 4, rowH - 2)
          local isCustom = type(state.allRepeats[grp.name]) == "number"
          local val = F.groupRepeatCount(grp)
          local base = PAL.button
          gc.color = grp.color and blendColor(base, grp.color, 0.30) or base
          gc:fillRect(rect)
          if grp.color then
            gc.color = grp.color
            gc:fillRect(Rectangle(rect.x + 1, rect.y + 1, 5, rect.height - 2))
          end
          gc.color = PAL.line
          gc:strokeRect(rect)
          local btnW = 18
          local valW = 28
          local plusR = Rectangle(rect.x + rect.width - btnW - 2, rect.y + 1, btnW, rect.height - 2)
          local valR = Rectangle(plusR.x - valW - 2, rect.y + 1, valW, rect.height - 2)
          local minusR = Rectangle(valR.x - btnW - 2, rect.y + 1, btnW, rect.height - 2)
          popZones.rows[#popZones.rows + 1] = {grp=grp, minus=minusR, plus=plusR, rect=rect}
          local nameMaxW = minusR.x - (rect.x + 10) - 4
          local label = grp.name .. (isCustom and "*" or "")
          drawText(gc, label, rect.x + 10, rect.y + 4, nameMaxW, val == 0 and PAL.dim or PAL.text)
          miniBtn(minusR, "-", false)
          miniBtn(valR, val == 0 and "Off" or (tostring(val) .. "x"), isCustom)
          miniBtn(plusR, "+", false)
        end
      end
    end,
    onmouseup=function(ev)
      if contains(ev.x, ev.y, popZones.defMinus) then
        state.defaultAllRepeats = math.max(0, state.defaultAllRepeats - 1)
        applyAndReload()
        return
      elseif contains(ev.x, ev.y, popZones.defPlus) then
        state.defaultAllRepeats = math.min(20, state.defaultAllRepeats + 1)
        applyAndReload()
        return
      elseif contains(ev.x, ev.y, popZones.defReset) then
        state.allRepeats = {}
        applyAndReload()
        return
      end
      for _, r in ipairs(popZones.rows or {}) do
        if contains(ev.x, ev.y, r.minus) then
          local cur = F.groupRepeatCount(r.grp)
          state.allRepeats[r.grp.name] = math.max(0, cur - 1)
          applyAndReload()
          return
        elseif contains(ev.x, ev.y, r.plus) then
          local cur = F.groupRepeatCount(r.grp)
          state.allRepeats[r.grp.name] = math.min(20, cur + 1)
          applyAndReload()
          return
        end
      end
    end,
    onwheel=function(ev)
      local d = (ev.deltaY or 0)
      if d == 0 or maxScroll == 0 then return end
      local nextScroll = math.max(0, math.min(maxScroll, scroll + (d > 0 and 1 or -1)))
      if nextScroll ~= scroll then scroll = nextScroll; pop:repaint() end
    end,
    onkeydown=function(ev)
      if ev.code == "Escape" then
        F.closeRepeatsMenu()
        pcall(function() ev:stopPropagation() end)
      end
    end,
  }
  repeatsMenuDlg = pop
  local okBounds, db = pcall(function() return dlg.bounds end)
  if okBounds and db then
    pop:show{wait=false, autoscrollbars=false, bounds=Rectangle(db.x + 24, db.y + 72, listW + 16, listH + 34)}
  else
    pop:show{wait=false, autoscrollbars=false}
  end
end

function F.fitScale(stage, image)
  local scale = math.min(stage.width/image.width,stage.height/image.height)
  -- Ambos modos ocupan el maximo espacio disponible, con zoom entero
  -- siempre que el lienzo quepa al menos a 1x.
  return scale >= 1 and math.floor(scale) or scale
end

-- El desplazamiento se guarda respecto al centro; se limita al area de la imagen.
function F.previewBounds(stage, width, height, scale)
  local w,h = math.max(1,math.floor(width*scale)),math.max(1,math.floor(height*scale))
  local cx = stage.x+math.floor((stage.width-w)/2)
  local cy = stage.y+math.floor((stage.height-h)/2)
  local pan = state.viewPan[state.mode]
  local x = w<=stage.width and cx or math.max(stage.x+stage.width-w,math.min(stage.x,cx+pan.x))
  local y = h<=stage.height and cy or math.max(stage.y+stage.height-h,math.min(stage.y,cy+pan.y))
  pan.x,pan.y = x-cx,y-cy
  return Rectangle(x,y,w,h)
end

function F.zoomStep(delta, ax, ay)
  local rect, stage, scale = state.previewRect,state.stageRect,state.viewScale
  if not rect or not stage or not scale then return end
  local newZoom = scale
  if delta>0 then
    for _,level in ipairs(ZOOM_LEVELS) do
      if level>scale+0.000001 then newZoom=level; break end
    end
  else
    for i=#ZOOM_LEVELS,1,-1 do
      if ZOOM_LEVELS[i]<scale-0.000001 then newZoom=ZOOM_LEVELS[i]; break end
    end
  end
  if newZoom==scale then return end
  if not ax or not ay or not contains(ax,ay,rect) or not contains(ax,ay,stage) then
    ax,ay=stage.x+stage.width/2,stage.y+stage.height/2
  end
  local w = math.max(1,math.floor(state.previewWidth*newZoom))
  local h = math.max(1,math.floor(state.previewHeight*newZoom))
  local u,v=(ax-rect.x)/rect.width,(ay-rect.y)/rect.height
  local centerX=stage.x+math.floor((stage.width-w)/2)
  local centerY=stage.y+math.floor((stage.height-h)/2)
  local pan=state.viewPan[state.mode]
  pan.x=math.floor(ax-u*w-centerX+0.5)
  pan.y=math.floor(ay-v*h-centerY+0.5)
  state.viewZoom[state.mode]=newZoom
  boundsDirty=2
  F.repaint()
end

function F.resetZoom()
  state.viewZoom[state.mode]=nil
  state.viewPan[state.mode]={x=0,y=0}
  state.zoomDrag=nil
  boundsDirty=2
  F.repaint()
end

function F.togglePixelGrid()
  state.pixelGrid=not state.pixelGrid
  boundsDirty=2
  F.repaint()
end

-- Guias de pantalla: una celda por pixel de origen. El rectangulo completo
-- mantiene la misma fase al desplazar la vista o recortar pixeles parciales.
function F.drawPixelGrid(gc, image, rect, visible, sx1, sy1, sx2, sy2)
  local scaleX,scaleY=rect.width/image.width,rect.height/image.height
  if math.min(scaleX,scaleY)<2 then return end
  local bg=state.background
  local ink=(state.transparent or (bg.red*299+bg.green*587+bg.blue*114)<128000) and 255 or 0
  -- A escala baja una linea ocupa gran parte de la celda. Suavizar tambien las marcas.
  local zoom=math.min(scaleX,scaleY)
  local alpha=math.min(62,math.floor(zoom*8))
  local accent=math.min(35,math.floor(zoom*4.5))
  local fine=Color{r=ink,g=ink,b=ink,a=alpha}
  local major=Color{r=ink,g=ink,b=ink,a=alpha+accent}
  -- Solo iterar los limites de pixel visibles. Cada octava linea ayuda a contar.
  for col=math.max(1,sx1),math.min(image.width-1,sx2-1) do
    local x=rect.x+math.floor(col*scaleX)
    if x>=visible.x and x<visible.x+visible.width then
      gc.color=col%8==0 and major or fine
      gc:fillRect(Rectangle(x,visible.y,1,visible.height))
    end
  end
  for row=math.max(1,sy1),math.min(image.height-1,sy2-1) do
    local y=rect.y+math.floor(row*scaleY)
    if y>=visible.y and y<visible.y+visible.height then
      gc.color=row%8==0 and major or fine
      gc:fillRect(Rectangle(visible.x,y,visible.width,1))
    end
  end
end

function F.drawPreview(gc, image, width, height)
  if width<=16 or height<=36 then return end
  local stage=Rectangle(8,30,width-16,height-34)
  local scale=state.viewZoom[state.mode] or F.fitScale(stage,image)
  local rect=F.previewBounds(stage,image.width,image.height,scale)
  state.stageRect,state.previewRect,state.viewScale=stage,rect,scale
  state.previewWidth,state.previewHeight=image.width,image.height
  local left,top=math.max(stage.x,rect.x),math.max(stage.y,rect.y)
  local right,bottom=math.min(stage.x+stage.width,rect.x+rect.width),math.min(stage.y+stage.height,rect.y+rect.height)
  if right<=left or bottom<=top then return end
  local visible=Rectangle(left,top,right-left,bottom-top)
  if state.transparent then
    F.drawChecker(gc,visible)
  else
    gc.color=state.background
    gc:fillRect(visible)
  end

  -- Dibujar solo el tramo visible, manteniendo la escala de la imagen.
  local sx1=math.max(0,math.floor((left-rect.x)*image.width/rect.width))
  local sy1=math.max(0,math.floor((top-rect.y)*image.height/rect.height))
  local sx2=math.min(image.width,math.ceil((right-rect.x)*image.width/rect.width))
  local sy2=math.min(image.height,math.ceil((bottom-rect.y)*image.height/rect.height))
  local dx1=rect.x+math.floor(sx1*rect.width/image.width)
  local dy1=rect.y+math.floor(sy1*rect.height/image.height)
  local dx2=rect.x+math.floor(sx2*rect.width/image.width)
  local dy2=rect.y+math.floor(sy2*rect.height/image.height)
  if sx2>sx1 and sy2>sy1 then
    gc:drawImage(image,Rectangle(sx1,sy1,sx2-sx1,sy2-sy1),
      Rectangle(dx1,dy1,math.max(1,dx2-dx1),math.max(1,dy2-dy1)))
  end

  -- Los pixeles parciales que exceden el recorte quedan cubiertos por el margen.
  gc.color=PAL.surface
  gc:fillRect(Rectangle(0,0,width,stage.y))
  gc:fillRect(Rectangle(0,stage.y+stage.height,width,height-(stage.y+stage.height)))
  gc:fillRect(Rectangle(0,stage.y,stage.x,stage.height))
  gc:fillRect(Rectangle(stage.x+stage.width,stage.y,width-stage.x-stage.width,stage.height))
  if state.pixelGrid then F.drawPixelGrid(gc,image,rect,visible,sx1,sy1,sx2,sy2) end
  gc.color=PAL.line
  gc:strokeRect(visible)
end

function F.drawToolbar(gc,width)
  gc.color = PAL.bar
  gc:fillRect(Rectangle(0,0,width,26))
  -- Izquierda: boton de modo (Paralela / Giro) + Repeticiones (en Todas) + indicador de frame
  local modeLabel = state.mode == MODE_POSE and tr("Giro", "Spin") or tr("Paralela", "Parallel")
  F.drawButton(gc,"mode",modeLabel,Rectangle(4,4,58,18))
  local navX = 66
  if state.group and state.group.all then
    local repLabel = state.defaultAllRepeats > 0 and (tostring(state.defaultAllRepeats) .. "x") or "Rep"
    local repRect = Rectangle(65, 4, 42, 18)
    state.zones.repeats = repRect
    gc.color = (repeatsMenuDlg ~= nil) and PAL.active or PAL.button
    gc:fillRect(repRect)
    gc.color = PAL.line
    gc:strokeRect(repRect)
    local rsz = gc:measureText(repLabel)
    gc.color = PAL.text
    gc:fillText(repLabel, repRect.x + 5, repRect.y + math.floor((repRect.height - rsz.height) / 2))
    drawArrow(gc, repRect.x + repRect.width - 8, repRect.y + math.floor(repRect.height / 2), repeatsMenuDlg ~= nil)
    navX = 111
  end
  local navigation
  if state.mode == MODE_POSE then
    navigation=string.format("F%d/%d",state.pose,state.maxPose)
    local current = state.rotationScenes[state.rotationIndex]
    if current then
      if state.group and state.group.all and current.groupName then
        navigation=current.groupName.." "..navigation
      end
      navigation=navigation.." | "..current.perspective.name
    end
  else
    local scene=state.scenes[state.scene]
    navigation=""
    if scene and scene.indices then
      local perspectives=scene.perspectives or state.perspectives
      local ordinal,total
      for i,p in ipairs(perspectives) do
        local o=scene.indices[i]
        if not p.absent and o then
          if not ordinal then ordinal,total=o,p.length
          else total=math.max(total,p.length) end
        end
      end
      if ordinal then navigation=string.format("F%d/%d",ordinal,total) end
      if state.group and state.group.all and scene.groupName then
        navigation=scene.groupName..(navigation~="" and (" "..navigation) or "")
      end
    end
  end
  -- Derecha: Ref + Zoom
  local rx=math.max(navX+120,width-130)
  local zx=rx+34
  F.drawButton(gc,"refresh","Ref",Rectangle(rx,4,30,18))
  F.drawButton(gc,"zoomOut","-",Rectangle(zx,4,22,18))
  F.drawButton(gc,"zoomReset",string.format("%.2gx",state.viewScale or 1),Rectangle(zx+25,4,42,18),state.viewZoom[state.mode]~=nil)
  F.drawButton(gc,"zoomIn","+",Rectangle(zx+70,4,22,18))
  -- Centro: controles de reproduccion (< Play/Pausa > y P< P> en Giro)
  local ctrlW = (state.mode == MODE_POSE) and 161 or 107
  local cx = math.floor((width - ctrlW) / 2)
  local minCx = navX + 28
  local maxCx = rx - ctrlW - 4
  if maxCx < minCx then cx = navX + 4 else cx = math.max(minCx, math.min(maxCx, cx)) end
  if state.pixelGrid and state.viewScale and state.viewScale<2 then
    navigation=tr("Px: zoom 2x o mas","Px: zoom 2x or more")
  end
  drawText(gc,navigation,navX,7,cx-navX-4)
  local x = cx
  F.drawButton(gc,"previous","<",Rectangle(x,4,24,18)); x=x+27
  local playing = (state.mode == MODE_POSE and state.rotationPlaying) or
    (state.mode == MODE_PARALLEL and state.playing)
  local label = playing and tr("Pausa", "Pause") or "Play"
  if state.selectionPaused and playing then label = tr("Selec.", "Sel.") end
  F.drawButton(gc,"play",label,Rectangle(x,4,53,18),playing and not state.selectionPaused)
  x=x+56
  F.drawButton(gc,"next",">",Rectangle(x,4,24,18)); x=x+28
  if state.mode == MODE_POSE then
    F.drawButton(gc,"prevPersp","P<",Rectangle(x,4,24,18)); x=x+26
    F.drawButton(gc,"nextPersp","P>",Rectangle(x,4,24,18))
  end
end

function F.onPaint(ev)
  F.captureBounds()
  local gc=ev.context
  local width,height=gc.width,gc.height
  state.zones={}
  state.previewRect,state.stageRect,state.viewScale=nil,nil,nil
  gc.color=PAL.surface
  gc:fillRect(Rectangle(0,0,width,height))

  local scene=F.currentScene()
  if not state.model or not state.layout or not scene or not F.spriteAlive(state.sprite) then
    local message=state.error or (not state.sprite and "Abre un sprite."
      or "Elige un tag padre que tenga subtags de perspectiva.")
    drawText(gc,message,8,46,width-16,PAL.dim)
    F.drawToolbar(gc,width)
    return
  end
  -- Los repintados del lienzo pueden repetir la misma escena muchas veces.
  local model = state.model
  local onionKey = state.onion and (state.onionOpacity*4 + (state.onionPrev and 1 or 0) + (state.onionNext and 2 or 0)) or 0
  if state.mode == MODE_POSE and state.onionAngles and state.onion then onionKey=onionKey+512 end
  if model.lastScene ~= scene or model.lastLayout ~= state.layout or model.lastOnion ~= onionKey
      or model.lastReflection ~= state.reflection or model.lastOpacity ~= state.reflectionOpacity then
    model.lastPreview = F.sceneImage(scene,true,true)
    model.lastOnion = onionKey
    model.lastScene, model.lastLayout = scene, state.layout
    model.lastReflection, model.lastOpacity = state.reflection, state.reflectionOpacity
  end
  F.drawPreview(gc,model.lastPreview,width,height)
  F.drawToolbar(gc,width)
end

function F.hitTestParallel(mx, my)
  if state.mode ~= MODE_PARALLEL then return nil end
  local rect = state.previewRect
  if not contains(mx, my, rect) or not contains(mx, my, state.stageRect) or not state.layout or not state.model then
    return nil
  end
  local sx = (mx - rect.x) * state.layout.width / rect.width
  local sy = (my - rect.y) * state.layout.height / rect.height
  local scene = F.currentScene()
  local perspectives = scene and (scene.perspectives or state.perspectives) or {}
  local order = Render.depthOrder(perspectives)
  -- Recorrer de frente hacia atras (Down primero, Up ultimo) para coincidir con el orden visual.
  for k = #order, 1, -1 do
    local i = order[k]
    local pos = state.layout.positions[i]
    local perspective = perspectives[i]
    local b = pos and perspective and state.model:perspectiveBounds(perspective)
    if b and sx >= pos.x + b.x and sy >= pos.y + b.y and sx < pos.x + b.x + b.width and sy < pos.y + b.y + b.height then
      return i
    end
  end
  return nil
end

function F.jumpToParallelPerspective(idx)
  if not idx or not F.spriteAlive(state.sprite) or app.activeSprite ~= state.sprite then return end
  local scene = F.currentScene()
  if not scene or not scene.indices then return end
  local perspectives = scene.perspectives or state.perspectives
  local p = perspectives[idx]
  local ordinal = scene.indices[idx]
  if not p or p.absent or not ordinal or ordinal < 1 or ordinal > p.length then return end
  local targetNum = p.from + ordinal - 1
  if state.sprite.frames[targetNum] then
    state.lastFrameNum = targetNum
    pcall(function()
      app.activeFrame = state.sprite.frames[targetNum]
      app.refresh()
    end)
  end
end

function F.jumpToPoseScene()
  if state.mode ~= MODE_POSE or not F.spriteAlive(state.sprite) or app.activeSprite ~= state.sprite then return end
  local scene = state.rotationScenes[state.rotationIndex]
  local p = scene and scene.perspective
  local ordinal = scene and scene.ordinal
  if not p or p.absent or not ordinal or ordinal < 1 or ordinal > p.length then return end
  local targetNum = p.from + ordinal - 1
  if state.sprite.frames[targetNum] then
    state.lastFrameNum = targetNum
    pcall(function()
      app.activeFrame = state.sprite.frames[targetNum]
      app.refresh()
    end)
  end
end

function F.onMouseDown(ev)
  state.clickCandidate = nil
  if contains(ev.x,ev.y,state.zones.mode) then F.switchMode(state.mode == MODE_POSE and MODE_PARALLEL or MODE_POSE)
  elseif contains(ev.x,ev.y,state.zones.repeats) then F.openRepeatsMenu()
  elseif contains(ev.x,ev.y,state.zones.previous) then F.step(-1)
  elseif contains(ev.x,ev.y,state.zones.next) then F.step(1)
  elseif contains(ev.x,ev.y,state.zones.prevPersp) then F.stepPerspective(-1)
  elseif contains(ev.x,ev.y,state.zones.nextPersp) then F.stepPerspective(1)
  elseif contains(ev.x,ev.y,state.zones.play) then F.togglePlay()
  elseif contains(ev.x,ev.y,state.zones.refresh) then F.refreshSprites()
  elseif contains(ev.x,ev.y,state.zones.zoomOut) then F.zoomStep(-1)
  elseif contains(ev.x,ev.y,state.zones.zoomIn) then F.zoomStep(1)
  elseif contains(ev.x,ev.y,state.zones.zoomReset) then F.resetZoom()
  elseif contains(ev.x,ev.y,state.stageRect) then
    if state.mode == MODE_PARALLEL then
      local hit = F.hitTestParallel(ev.x, ev.y)
      if hit then state.clickCandidate = {x=ev.x, y=ev.y, idx=hit} end
    elseif state.mode == MODE_POSE and contains(ev.x, ev.y, state.previewRect) then
      state.clickCandidate = {x=ev.x, y=ev.y, pose=true}
    end
    if state.previewRect and
        (state.previewRect.width>state.stageRect.width or state.previewRect.height>state.stageRect.height) then
      local pan=state.viewPan[state.mode]
      state.zoomDrag={x=ev.x,y=ev.y,panX=pan.x,panY=pan.y}
      state.hover=nil
    end
  end
end

function F.onMouseMove(ev)
  if state.zoomDrag then
    local drag=state.zoomDrag
    local pan=state.viewPan[state.mode]
    pan.x=drag.panX+ev.x-drag.x
    pan.y=drag.panY+ev.y-drag.y
    F.repaint()
    return
  end
  if state.mode == MODE_POSE then return end
  local hover = F.hitTestParallel(ev.x, ev.y)
  if hover~=state.hover then state.hover=hover; F.repaint() end
end

function F.onMouseUp(ev)
  local cand = state.clickCandidate
  state.clickCandidate = nil
  state.zoomDrag = nil
  if cand then
    local dx = math.abs((ev and ev.x or cand.x) - cand.x)
    local dy = math.abs((ev and ev.y or cand.y) - cand.y)
    if dx <= 3 and dy <= 3 then
      if cand.idx then
        F.jumpToParallelPerspective(cand.idx)
      elseif cand.pose then
        F.jumpToPoseScene()
      end
    end
  end
end

function F.onWheel(ev)
  local delta=ev.deltaY or 0
  if delta~=0 and contains(ev.x,ev.y,state.stageRect) then
    if state.mode == MODE_POSE and not state.rotationPlaying and ev.ctrlKey then
      F.stepPerspective(delta>0 and 1 or -1)
    elseif ev.altKey then
      F.step(delta>0 and 1 or -1)
    else
      F.zoomStep(delta<0 and 1 or -1,ev.x,ev.y)
    end
  end
end

function F.onKeyDown(ev)
  -- La barra vertical cambia de tecla fisica segun la distribucion.
  local pipe=ev.key=="|" or ((ev.key==nil or ev.key=="") and
    (ev.code=="Backquote" or ev.code=="Backslash" or ev.code=="IntlBackslash"))
  if pipe and not ev.metaKey and not (ev.ctrlKey and not ev.altKey) then
    if (ev.repeatCount or 0)==0 then F.togglePixelGrid() end
  elseif ev.code=="ArrowLeft" then F.step(-1)
  elseif ev.code=="ArrowRight" then F.step(1)
  elseif ev.code=="ArrowUp" and state.mode==MODE_POSE then F.stepPerspective(-1)
  elseif ev.code=="ArrowDown" and state.mode==MODE_POSE then F.stepPerspective(1)
  elseif ev.code=="Space" then F.togglePlay()
  elseif ev.code=="F5" or ev.code=="KeyR" then F.refreshSprites()
  elseif ev.code=="Equal" or ev.code=="NumpadAdd" then F.zoomStep(1)
  elseif ev.code=="Minus" or ev.code=="NumpadSubtract" then F.zoomStep(-1)
  else return end
  pcall(function() ev:stopPropagation() end)
end

-- La seleccion puede cambiar sin modificar pixeles. Mantener separados
-- el bloqueo temporal del lienzo y la eleccion Play/Pausa de cada modo.
function F.pauseForSelection(now)
  local selection = state.sprite and state.sprite.selection
  local selected = selection and not selection.isEmpty or false
  if selected ~= state.selectionPaused then
    state.selectionPaused = selected
    state.clock = now
    if not selected and state.dirtyAt then state.dirtyAt = now end
    F.repaint()
  end
  return selected
end

function F.tick()
  if closing or exporting or not dlg then return end
  F.siteChanged()
  local now=os.clock()
  -- No recomponer el sprite ni avanzar el reloj durante la transformacion.
  if F.pauseForSelection(now) then return end
  if state.model and not state.dirtyAt and now >= (state.nextVisibilityCheck or 0) then
    state.nextVisibilityCheck = now + 0.2
    if state.model.visibility ~= Render.visibility(state.sprite) then
      state.dirtyAt = now
    end
  end
  if state.dirtyAt and now>=state.dirtyAt then
    state.dirtyAt=nil
    F.refreshSprites()
  end
  -- En animaciones muy grandes evitar leer el lienzo durante la edicion.
  if state.dirtyAt and state.model and not state.model.complete then
    state.clock = now
    return
  end
  local dt=now-state.clock
  state.clock=now
  local rotating = state.mode==MODE_POSE
  local scenes = rotating and state.rotationScenes or state.scenes
  local playing = rotating and state.rotationPlaying or (not rotating and state.playing)
  if not playing or #scenes<2 then return end
  local current = rotating and state.rotationIndex or state.scene
  if dt<0 then dt=0 end
  local speedScale = (state.speed or 100) / 100
  state.elapsed=state.elapsed+math.min(dt,0.5)*speedScale
  local changed=false
  local iterations=0
  while state.elapsed>=scenes[current].duration and iterations<512 do
    state.elapsed=state.elapsed-scenes[current].duration
    current=current%#scenes+1
    changed=true
    iterations=iterations+1
  end
  if rotating then state.rotationIndex=current else state.scene=current end
  if changed then F.repaint() end
end

function F.defaultExportFolder()
  local candidates = {}
  local userProfile = os.getenv("USERPROFILE")
  local oneDrive = os.getenv("OneDrive") or os.getenv("OneDriveConsumer")
  local home = os.getenv("HOME")
  if userProfile and userProfile ~= "" then
    candidates[#candidates+1] = app.fs.joinPath(userProfile, "Desktop")
    candidates[#candidates+1] = app.fs.joinPath(userProfile, "Escritorio")
  end
  if oneDrive and oneDrive ~= "" then
    candidates[#candidates+1] = app.fs.joinPath(oneDrive, "Desktop")
    candidates[#candidates+1] = app.fs.joinPath(oneDrive, "Escritorio")
  end
  if home and home ~= "" then
    candidates[#candidates+1] = app.fs.joinPath(home, "Desktop")
    candidates[#candidates+1] = app.fs.joinPath(home, "Escritorio")
  end
  for _, dir in ipairs(candidates) do
    local ok, exists = pcall(app.fs.isDirectory, dir)
    if ok and exists then return dir end
  end
  local folder = ""
  pcall(function() folder = app.fs.filePath(state.sprite.filename) or "" end)
  return folder
end

function F.exportGif()
  local rotating = state.mode==MODE_POSE
  local scenes = rotating and state.rotationScenes or state.scenes
  if not state.model or #scenes==0 or not F.spriteAlive(state.sprite) then return end
  local suffix = rotating and ("_giro_F"..state.pose..".gif") or "_perspectivas.gif"
  local name=(state.group.name or "Animacion"):gsub('[<>:"/\\|?*]','_')..suffix
  local filename=name
  pcall(function()
    local folder=F.defaultExportFolder()
    if folder and folder~="" then filename=app.fs.joinPath(folder,name) end
  end)
  local picker=Dialog{title=tr("Exportar comparacion GIF", "Export comparison GIF")}
  picker:file{id="filename",label=tr("Guardar GIF", "Save GIF"),filename=filename,save=true,filetypes={"gif"}}
  picker:combobox{id="scale",label=tr("Escala", "Scale"),options={"1x","2x","3x","4x","6x","8x"},option=rotating and "1x" or "2x"}
  picker:label{text=rotating and tr("Exporta el giro de la pose elegida en el lienzo original.", "Exports the pose turntable on the original canvas.") or
    tr("Exporta las animaciones paralelas en la distribucion circular.", "Exports all parallel animations in the circular layout.")}
  picker:button{id="save",text=tr("Guardar GIF", "Save GIF")}
  picker:button{id="cancel",text=tr("Cancelar", "Cancel")}
  picker:show{wait=true}
  local data=picker.data
  if not data.save or not data.filename or data.filename=="" then return end
  local output=data.filename
  if output:lower():sub(-4)~=".gif" then output=output..".gif" end
  if app.fs.isFile(output) and app.alert{title="Reemplazar GIF", text="Ya existe el archivo seleccionado.",buttons={"Reemplazar","Cancelar"}}~=1 then return end
  local scale=tonumber((data.scale or "1x"):match("%d+")) or 1
  exporting=true
  local ok, success, err=pcall(Export.gif,output,scenes,function(scene)
    local image=F.sceneImage(scene,state.transparent)
    if scale~=1 then
      image:resize{width=image.width*scale,height=image.height*scale,method="nearest"}
    end
    return image
  end)
  exporting=false
  state.clock=os.clock()
  if not ok then
    app.alert{title="No se pudo exportar",text=tostring(success)}
  elseif not success then
    app.alert{title="No se pudo exportar",text=tostring(err)}
  else
    app.alert{title="GIF exportado",text=output}
  end
  F.siteChanged()
  F.repaint()
end

function Export.saveSheet(sheet, path)
  local ok, saved = pcall(function() return sheet:saveAs(path) end)
  if not ok or not saved then
    local message = tr("No se pudo guardar el PNG", "Could not save PNG") .. " - " .. path
    if not ok then message = message .. "\n" .. tostring(saved) end
    error(message, 0)
  end
end

function F.exportSpritesheet()
  if not state.group or not F.spriteAlive(state.sprite) then return end
  local name=(state.group.name or "Animacion"):gsub('[<>:"/\\|?*]','_').."_spritesheet.png"
  local filename=name
  pcall(function()
    local folder=F.defaultExportFolder()
    if folder and folder~="" then filename=app.fs.joinPath(folder,name) end
  end)
  local picker=Dialog{title=tr("Exportar Spritesheet", "Export Spritesheet")}
  picker:file{id="filename",label=tr("Guardar PNG", "Save PNG"),filename=filename,save=true,filetypes={"png"}}
  picker:combobox{id="scale",label=tr("Escala", "Scale"),options={"1x","2x","3x","4x","6x","8x"},option="1x"}
  picker:check{id="mirror",label=tr("Perspectivas", "Perspectives"),text=tr("Completar en espejo", "Complete mirrored"),selected=false}
  picker:label{text=tr("Fondo transparente. Cada perspectiva se exporta en una fila.", "Transparent background. Each perspective is exported on one row.")}
  picker:button{id="save",text=tr("Guardar PNG", "Save PNG")}
  picker:button{id="cancel",text=tr("Cancelar", "Cancel")}
  picker:show{wait=true}
  local data=picker.data
  if not data.save or not data.filename or data.filename=="" then return end
  local output=data.filename
  if output:lower():sub(-4)~=".png" then output=output..".png" end
  if app.fs.isFile(output) and app.alert{title="Reemplazar PNG", text="Ya existe el archivo seleccionado.",buttons={"Reemplazar","Cancelar"}}~=1 then return end
  local scale=tonumber((data.scale or "1x"):match("%d+")) or 1
  local useMirror=data.mirror == true

  exporting=true
  local ok, err = pcall(function()
    local selectedGroups = state.group.all and state.groups or {state.group}
    local rows = {}
    local maxCols = 0
    for _, grp in ipairs(selectedGroups) do
      local list = {}
      if useMirror then
        -- Conserva las perspectivas dibujadas en su orden y agrega las espejeadas faltantes.
        local counts = {}
        for _, p in ipairs(grp.perspectives or {}) do
          local copy = {}
          for k, v in pairs(p) do copy[k] = v end
          copy.mirrored = false
          list[#list+1] = copy
          if copy.direction and directionOrder[copy.direction] then
            counts[copy.direction] = (counts[copy.direction] or 0) + 1
          end
        end
        local origCount = #list
        for i = 1, origCount do
          local src = list[i]
          local target = oppositeHorizontal[src.direction]
          if target and counts[src.direction] == 1 and not counts[target] then
            list[#list+1] = {
              name=directionNames[target], from=src.from, to=src.to,
              length=src.length, direction=target, mirrored=true,
              sourceName=src.name, aniDir=src.aniDir,
            }
            counts[target] = 1
          end
        end
      else
        for _, p in ipairs(grp.perspectives or {}) do
          local copy = {}
          for k, v in pairs(p) do copy[k] = v end
          copy.mirrored = false
          list[#list+1] = copy
        end
      end
      for _, p in ipairs(list) do
        if not p.absent and p.length and p.length > 0 then
          rows[#rows+1] = p
          if p.length > maxCols then maxCols = p.length end
        end
      end
    end
    if #rows == 0 or maxCols == 0 then
      error("No hay frames disponibles para exportar.")
    end
    local model = Render.new(state.sprite, rows, false, true)
    local cw, ch = state.sprite.width, state.sprite.height
    local sheet = Image(cw * maxCols, ch * #rows, ColorMode.RGB)
    sheet:clear(0)
    for rowIdx, p in ipairs(rows) do
      local oy = (rowIdx - 1) * ch
      for ordinal = 1, p.length do
        local pose = model:get(p, ordinal)
        if pose then
          local ox = (ordinal - 1) * cw
          sheet:drawImage(pose, Point(ox + model.x, oy + model.y), 255, BlendMode.NORMAL)
        end
      end
    end
    if scale ~= 1 then
      sheet:resize{width=sheet.width * scale, height=sheet.height * scale, method="nearest"}
    end
    Export.saveSheet(sheet, output)
  end)
  exporting=false
  state.clock=os.clock()
  if not ok then
    app.alert{title="No se pudo exportar",text=tostring(err)}
  else
    app.alert{title="Spritesheet exportado",text=output}
  end
  F.siteChanged()
  F.repaint()
end

function F.finish(capture)
  if closing then return end
  F.captureBounds(not capture)
  closing=true
  F.closeOnionMenu()
  F.closeAnimationMenu()
  F.closeReflectionMenu()
  F.closeRepeatsMenu()
  F.closeCropMenu()
  if playbackTimer then pcall(function() playbackTimer:stop() end) end
  if boundsTimer then pcall(function() boundsTimer:stop() end) end
  F.detachSprite()
  if siteListener then pcall(function() app.events:off(siteListener) end) end
  F.savePrefs()
end

F.bindSprite(app.activeSprite)
if not lastBounds then lastBounds=F.defaultWindowBounds() end
local options=F.animationOptions()

dlg=Dialog{
  title=tr("Comparador de Perspectivas", "8-Dir Turntable"),
  onclose=function()
    F.finish(false)
    if _G.__COMPARADOR_PERSPECTIVAS_DLG==dlg then
      _G.__COMPARADOR_PERSPECTIVAS_DLG=nil
      _G.__COMPARADOR_PERSPECTIVAS_SAVE=nil
    end
    dlg=nil
  end,
}
local headerZones = {}
dlg:canvas{
  id="topBar", width=310, height=20, hexpand=true, vexpand=false, onkeydown=F.onKeyDown,
  onpaint=function(ev)
    local gc = ev.context
    local w, h = gc.width, gc.height
    headerZones = {}
    local gap = 4
    local optW = 74
    local pxW = 30
    local animW = math.max(80, w - optW - 68 - pxW - 3*gap)
    local animRect = Rectangle(0, 0, animW, h)
    local onionRect = Rectangle(animW + gap, 0, 52, h)
    local onionDrop = Rectangle(onionRect.x + 52, 0, 16, h)
    local pxRect = Rectangle(onionDrop.x + onionDrop.width + gap, 0, pxW, h)
    local optRect = Rectangle(pxRect.x + pxW + gap, 0, optW, h)
    headerZones.px = pxRect
    headerZones.onion,headerZones.onionDrop = onionRect,onionDrop
    headerZones.anim = animRect
    headerZones.opt = optRect
    local g = state.group
    F.paintAnimationRow(gc, animRect,
      g and g.label or NO_GROUP, g and g.color or nil, g and g.all == true,
      false, false, true)
    gc.color = state.onion and PAL.active or PAL.button
    gc:fillRect(onionRect)
    gc.color = PAL.line
    gc:strokeRect(onionRect)
    local size = gc:measureText("Onion")
    gc.color = PAL.text
    gc:fillText("Onion",onionRect.x + math.floor((52-size.width)/2),math.floor((h-size.height)/2))
    if state.onion then
      local previousKey,nextKey=F.onionKeys()
      if state.onionPrev then
        gc.color=F.onionColor(previousKey)
        gc:fillRect(Rectangle(onionRect.x+1,h-4,25,3))
      end
      if state.onionNext then
        gc.color=F.onionColor(nextKey)
        gc:fillRect(Rectangle(onionRect.x+26,h-4,25,3))
      end
    end
    gc.color = onionMenuDlg and PAL.active or PAL.button
    gc:fillRect(onionDrop)
    gc.color = PAL.line
    gc:strokeRect(onionDrop)
    drawArrow(gc,onionDrop.x+8,math.floor(h/2),onionMenuDlg~=nil)
    gc.color = state.pixelGrid and PAL.active or PAL.button
    gc:fillRect(pxRect)
    gc.color = PAL.line
    gc:strokeRect(pxRect)
    local pxSize=gc:measureText("Px")
    gc.color = PAL.text
    gc:fillText("Px",pxRect.x+math.floor((pxW-pxSize.width)/2),math.floor((h-pxSize.height)/2))
    -- Boton Opciones con flecha pixel-art
    local optLabel = tr("Opciones", "Options")
    gc.color = state.showOptions and PAL.active or PAL.button
    gc:fillRect(optRect)
    gc.color = PAL.line
    gc:strokeRect(optRect)
    local osz = gc:measureText(optLabel)
    gc.color = PAL.text
    gc:fillText(optLabel, optRect.x + 6, math.floor((h - osz.height) / 2))
    drawArrow(gc, optRect.x + optRect.width - 9, math.floor(h / 2), state.showOptions)
  end,
  onmouseup=function(ev)
    if contains(ev.x, ev.y, headerZones.px) then
      F.togglePixelGrid()
    elseif contains(ev.x, ev.y, headerZones.onion) then
      F.closeOnionMenu()
      state.onion=not state.onion
      if state.onion and not (state.onionPrev or state.onionNext) then
        state.onionPrev,state.onionNext=true,true
      end
      boundsDirty=2
      F.repaint()
    elseif contains(ev.x, ev.y, headerZones.onionDrop) then
      F.openOnionMenu()
    elseif contains(ev.x, ev.y, headerZones.anim) then
      F.closeOnionMenu()
      F.openAnimationMenu()
    elseif contains(ev.x, ev.y, headerZones.opt) then
      F.closeOnionMenu()
      F.closeAnimationMenu()
  F.closeReflectionMenu()
  F.closeRepeatsMenu()
  F.closeCropMenu()
      F.toggleOptions()
    end
  end,
  onwheel=function(ev)
    local d = ev.deltaY or 0
    if d == 0 then return end
    if contains(ev.x, ev.y, headerZones.anim) then
      F.stepAnimation(d > 0 and 1 or -1)
    end
  end,
}
dlg:newrow()
dlg:check{
  id="mirror",label=tr("Opciones", "Options"),text=tr("Espejo", "Mirror"),selected=state.mirror,
  visible=state.showOptions,
  onclick=function() state.mirror=dlg.data.mirror; F.loadGroup(state.group,true) end,
}
local initPingPong = state.rotationPingPong
if state.mode == MODE_PARALLEL then initPingPong = state.parallelPingPong end
dlg:check{
  id="pingpong",text="Ping-pong",
  selected=initPingPong,
  visible=state.showOptions,
  enabled=(state.mode == MODE_PARALLEL) or (state.mode == MODE_POSE and not state.mirror),
  onclick=function()
    if updating then return end
    if state.mode == MODE_PARALLEL then
      state.parallelPingPong = dlg.data.pingpong
      boundsDirty = 2
      F.loadGroup(state.group, true)
    elseif not state.mirror then
      state.rotationPingPong = dlg.data.pingpong
      state.rotationScenes = F.makeRotationScenes()
      state.rotationIndex, state.elapsed, state.clock = 1, 0, os.clock()
      boundsDirty = 2
      F.repaint()
    end
  end,
}
dlg:check{
  id="fixedCenter", text=tr("Centro fijo", "Fixed center"), visible=state.showOptions and state.mode == MODE_PARALLEL,
  selected=state.fixedCenter, enabled=not (state.group and state.group.all),
  onclick=function()
    if updating or (state.group and state.group.all) then return end
    state.fixedCenter=dlg.data.fixedCenter
    F.loadGroup(state.group,true)
  end,
}
dlg:check{id="transparent",text=tr("Transparente", "Transparent"),selected=state.transparent,visible=state.showOptions,onclick=function() state.transparent=dlg.data.transparent; F.repaint() end}
local actionZones = {}
dlg:canvas{
  id="optionsActions", width=310, height=20, visible=state.showOptions, hexpand=true, vexpand=false,
  onpaint=function(ev)
    local gc = ev.context
    local w, h = gc.width, gc.height
    actionZones = {}
    local gap = 4
    local bgW = 54
    local refW = 56
    local refDropW = 14
    local marginW = 48
    local rem = math.max(70, w - bgW - refW - refDropW - marginW - gap * 4)
    local gifW = math.floor(rem * 0.48)
    local sheetW = rem - gifW
    local gifRect = Rectangle(0, 0, gifW, h)
    local sheetRect = Rectangle(gifW + gap, 0, sheetW, h)
    local bgRect = Rectangle(sheetRect.x + sheetRect.width + gap, 0, bgW, h)
    local refX = bgRect.x + bgRect.width + gap
    local refRect = Rectangle(refX, 0, refW, h)
    local refDropRect = Rectangle(refX + refW, 0, refDropW, h)
    local marginX = refDropRect.x + refDropRect.width + gap
    local marginRect = Rectangle(marginX, 0, w - marginX, h)
    actionZones.gif = gifRect
    actionZones.sheet = sheetRect
    actionZones.bg = bgRect
    actionZones.ref = refRect
    actionZones.refDrop = refDropRect
    actionZones.margin = marginRect
    local canExport = state.model ~= nil and #state.scenes > 0
    local function drawActBtn(rect, text, enabled, active)
      gc.color = active and PAL.active or (enabled and PAL.button or PAL.surface)
      gc:fillRect(rect)
      gc.color = PAL.line
      gc:strokeRect(rect)
      local sz = gc:measureText(text)
      gc.color = enabled and PAL.text or PAL.dim
      gc:fillText(text, rect.x + math.floor((rect.width - sz.width) / 2), math.floor((h - sz.height) / 2))
    end
    drawActBtn(gifRect, gifRect.width >= 78 and tr("Exportar GIF", "Export GIF") or "GIF", canExport, false)
    drawActBtn(sheetRect, sheetRect.width >= 88 and tr("Exportar Sheet", "Export Sheet") or "Sheet", canExport, false)
    -- Boton compacto de color de Fondo
    gc.color = PAL.button
    gc:fillRect(bgRect)
    gc.color = PAL.line
    gc:strokeRect(bgRect)
    local sw = Rectangle(bgRect.x + 4, bgRect.y + 4, 10, h - 8)
    gc.color = state.background
    gc:fillRect(sw)
    gc.color = PAL.line
    gc:strokeRect(sw)
    local bgLbl = tr("Fondo", "BG")
    local fsz = gc:measureText(bgLbl)
    gc.color = PAL.text
    gc:fillText(bgLbl, sw.x + sw.width + 4, math.floor((h - fsz.height) / 2))
    -- Casilla/boton compacto de Reflejo + desplegable de opacidad (5%-95%)
    gc.color = state.reflection and PAL.active or PAL.button
    gc:fillRect(refRect)
    gc.color = PAL.line
    gc:strokeRect(refRect)
    local cb = Rectangle(refRect.x + 4, refRect.y + 5, 8, h - 10)
    gc.color = state.reflection and PAL.text or PAL.surface
    gc:fillRect(cb)
    gc.color = PAL.line
    gc:strokeRect(cb)
    local refLbl = tr("Reflejo", "Reflect")
    local rsz = gc:measureText(refLbl)
    gc.color = PAL.text
    gc:fillText(refLbl, cb.x + cb.width + 3, math.floor((h - rsz.height) / 2))
    -- Flecha desplegable para opacidad del reflejo
    gc.color = reflectionMenuDlg and PAL.active or PAL.button
    gc:fillRect(refDropRect)
    gc.color = PAL.line
    gc:strokeRect(refDropRect)
    drawArrow(gc, refDropRect.x + math.floor(refDropRect.width / 2), math.floor(h / 2), reflectionMenuDlg ~= nil)
    -- Boton compacto de Margen
    local hasCrop = (state.crop.l ~= 0 or state.crop.r ~= 0 or state.crop.t ~= 0 or state.crop.b ~= 0)
    drawActBtn(marginRect, tr("Margen", "Margin"), true, cropMenuDlg ~= nil or hasCrop)
  end,
  onmouseup=function(ev)
    local canExport = state.model ~= nil and #state.scenes > 0
    if canExport and contains(ev.x, ev.y, actionZones.gif) then
      F.exportGif()
    elseif canExport and contains(ev.x, ev.y, actionZones.sheet) then
      F.exportSpritesheet()
    elseif contains(ev.x, ev.y, actionZones.bg) then
      F.pickBackgroundColor()
    elseif contains(ev.x, ev.y, actionZones.ref) then
      state.reflection = not state.reflection
      boundsDirty = 2
      F.updateRingLayout()
    elseif contains(ev.x, ev.y, actionZones.refDrop) then
      F.openReflectionMenu()
    elseif contains(ev.x, ev.y, actionZones.margin) then
      F.openCropMenu()
    end
  end,
  onwheel=function(ev)
    local d = ev.deltaY or 0
    if d ~= 0 and (contains(ev.x, ev.y, actionZones.ref) or contains(ev.x, ev.y, actionZones.refDrop)) then
      local step = d < 0 and 5 or -5
      state.reflectionOpacity = math.max(5, math.min(95, state.reflectionOpacity + step))
      if not state.reflection then
        state.reflection = true
        F.updateRingLayout()
      else
        F.repaint()
      end
      boundsDirty = 2
    end
  end,
}
local activeEditorCommit = nil
local function addSliderRow(opts)
  local boxW, gap = 46, 4
  local dragging, editing, editBuf, replaceOnType = false, false, "", false
  local lastW = 220
  local function commitEdit()
    if not editing then return end
    editing = false
    if activeEditorCommit == commitEdit then activeEditorCommit = nil end
    local v = tonumber(editBuf)
    if v then
      v = math.max(opts.inputMin, math.min(opts.inputMax, math.floor(v + 0.5)))
      opts.set(v)
    end
    F.repaint()
  end
  local function valueFromX(x)
    local sliderW = math.max(10, lastW - boxW - gap)
    local t = math.max(0, math.min(1, x / sliderW))
    return math.floor(opts.min + t * (opts.max - opts.min) + 0.5)
  end
  dlg:canvas{
    id=opts.id, label=opts.label, width=220, height=18,
    visible=opts.visible, hexpand=true, vexpand=false, focus=true,
    onpaint=function(ev)
      local gc = ev.context
      local w, h = gc.width, gc.height
      lastW = w
      local sliderW = math.max(10, w - boxW - gap)
      local boxX = sliderW + gap
      local val = opts.get()
      -- Barra deslizable (izquierda)
      gc.color = PAL.surface
      gc:fillRect(Rectangle(0, 0, sliderW, h))
      local t = math.max(0, math.min(1, (val - opts.min) / math.max(1, opts.max - opts.min)))
      local fillW = math.floor((sliderW - 2) * t + 0.5)
      if fillW > 0 then
        gc.color = dragging and PAL.active or PAL.button
        gc:fillRect(Rectangle(1, 1, fillW, h - 2))
      end
      gc.color = PAL.line
      gc:strokeRect(Rectangle(0, 0, sliderW, h))
      -- Caja numerica compacta (derecha)
      gc.color = Color{r=26, g=26, b=26}
      gc:fillRect(Rectangle(boxX, 0, boxW, h))
      gc.color = editing and PAL.active or PAL.line
      gc:strokeRect(Rectangle(boxX, 0, boxW, h))
      local txt = editing and (editBuf .. "|") or tostring(val)
      local sz = gc:measureText(txt)
      gc.color = PAL.text
      gc:fillText(txt, boxX + math.max(3, math.floor((boxW - sz.width) / 2)), math.floor((h - sz.height) / 2))
    end,
    onmousedown=function(ev)
      if activeEditorCommit and activeEditorCommit ~= commitEdit then activeEditorCommit() end
      local sliderW = math.max(10, lastW - boxW - gap)
      if ev.x >= sliderW + gap then
        editing = true
        editBuf = tostring(opts.get())
        replaceOnType = true
        activeEditorCommit = commitEdit
        F.repaint()
      else
        if editing then commitEdit() end
        dragging = true
        opts.set(valueFromX(ev.x))
        F.repaint()
      end
    end,
    onmousemove=function(ev)
      if dragging then
        opts.set(valueFromX(ev.x))
        F.repaint()
      end
    end,
    onmouseup=function()
      dragging = false
    end,
    onwheel=function(ev)
      if editing then commitEdit() end
      local d = (ev.deltaY or 0) < 0 and 1 or -1
      local step = ev.shiftKey and 1 or 5
      local v = math.max(opts.inputMin, math.min(opts.inputMax, opts.get() + d * step))
      opts.set(v)
      F.repaint()
    end,
    onkeydown=function(ev)
      if not editing then return end
      if ev.code == "Enter" or ev.code == "NumpadEnter" then
        commitEdit()
      elseif ev.code == "Escape" then
        editing = false
        if activeEditorCommit == commitEdit then activeEditorCommit = nil end
        F.repaint()
      elseif ev.code == "Backspace" then
        if replaceOnType then editBuf = "" else editBuf = editBuf:sub(1, -2) end
        replaceOnType = false
        F.repaint()
      else
        local digit = ev.code and (ev.code:match("^Digit(%d)$") or ev.code:match("^Numpad(%d)$"))
        if not digit and type(ev.key) == "string" and ev.key:match("^%d$") then digit = ev.key end
        if digit then
          if replaceOnType then
            editBuf = digit
            replaceOnType = false
          elseif #editBuf < 4 then
            editBuf = editBuf .. digit
          end
          F.repaint()
        else
          return
        end
      end
      pcall(function() ev:stopPropagation() end)
    end,
  }
end

addSliderRow{
  id="speedSlider", label=tr("Velocidad %", "Speed %"), min=20, max=400, inputMin=10, inputMax=1000,
  visible=state.showOptions,
  get=function() return state.speed end,
  set=function(v) state.speed = v; boundsDirty = 2 end,
}
addSliderRow{
  id="spacingSlider", label=tr("Separacion %", "Spacing %"), min=40, max=130, inputMin=20, inputMax=300,
  visible=state.showOptions and state.mode == MODE_PARALLEL,
  get=function() return state.ringSpacing end,
  set=function(v) state.ringSpacing = v; F.updateRingLayout(); boundsDirty = 2 end,
}
addSliderRow{
  id="roundnessSlider", label=tr("Redondez %", "Roundness %"), min=0, max=100, inputMin=0, inputMax=100,
  visible=state.showOptions and state.mode == MODE_PARALLEL,
  get=function() return state.ringRoundness end,
  set=function(v) state.ringRoundness = v; F.updateRingLayout(); boundsDirty = 2 end,
}
local footerLangRect = nil
dlg:newrow()
dlg:canvas{
  id="optionsFooter", width=310, height=16, visible=state.showOptions, hexpand=true, vexpand=false,
  onpaint=function(ev)
    local gc = ev.context
    local w, h = gc.width, gc.height
    footerLangRect = Rectangle(0, 1, 72, h - 2)
    gc.color = PAL.button
    gc:fillRect(footerLangRect)
    gc.color = PAL.line
    gc:strokeRect(footerLangRect)
    local lt = tr("Idioma: ES", "Lang: EN")
    local lsz = gc:measureText(lt)
    gc.color = PAL.text
    gc:fillText(lt, footerLangRect.x + math.floor((footerLangRect.width - lsz.width) / 2), math.floor((h - lsz.height) / 2))
    local cred = tr("por GoblinD", "by GoblinD")
    local csz = gc:measureText(cred)
    gc.color = Color{r=126, g=130, b=138, a=255}
    gc:fillText(cred, w - csz.width - 2, math.floor((h - csz.height) / 2))
  end,
  onmouseup=function(ev)
    if footerLangRect and contains(ev.x, ev.y, footerLangRect) then
      LANG = writeSharedLang((LANG == "en") and "es" or "en")
      ALL_GROUP.name = tr("Todas", "All")
      ALL_GROUP.label = tr("Todas", "All")
      NO_GROUP = tr("(Sin grupos de perspectivas)", "(No perspective groups)")
      F.syncOptionsVisibility(false)
      F.repaint()
    end
  end,
}
dlg:newrow()
dlg:newrow()
dlg:canvas{
  id="preview",width=math.max(310,lastBounds.width-16),
  height=math.max(130,lastBounds.height-150),
  hexpand=true,vexpand=true,focus=true,
  onpaint=F.onPaint,onmousedown=F.onMouseDown,onmousemove=F.onMouseMove,onkeydown=F.onKeyDown,
  onmouseup=F.onMouseUp,onwheel=F.onWheel,
  onmouseleave=function() state.zoomDrag=nil; state.hover=nil; F.repaint() end,
}
pcall(function() siteListener=app.events:on("sitechange",F.siteChanged) end)
_G.__COMPARADOR_PERSPECTIVAS_DLG=dlg
_G.__COMPARADOR_PERSPECTIVAS_SAVE=function() F.finish(true) end
-- Las coordenadas son relativas al editor. Un monitor conectado puede quedar
-- completamente fuera de el. Un relayout aqui puede recentrar la ventana.
local hasPrefs,singleWindow=pcall(function() return app.preferences.experimental.multiple_windows==false end)
if recoverWindow or (hasPrefs and singleWindow) then
  local w,h=app.window.width,app.window.height
  local b=lastBounds
  if w>0 and h>0 and (b.x<0 or b.y<0 or b.x+b.width>w or b.y+b.height>h) then
    lastBounds=Rectangle(math.max(0,(w-b.width)//2),math.max(0,(h-b.height)//2),b.width,b.height)
    boundsDirty=2
  end
end
dlg:show{wait=false,autoscrollbars=false,bounds=lastBounds}
pcall(function() dlg.bounds=lastBounds end)
readyBounds=true
F.captureBounds()
playbackTimer=Timer{interval=0.016,ontick=F.tick}
boundsTimer=Timer{interval=0.15,ontick=function()
  if closing or not dlg then return end
  if not F.captureBounds() and boundsDirty>0 then
    boundsDirty=boundsDirty-1
    if boundsDirty==0 then F.savePrefs() end
  end
end}
playbackTimer:start()
boundsTimer:start()
