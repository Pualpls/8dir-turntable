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
    local ok, first, last, name, aniDir, color = pcall(function()
      local c = tag.color
      local copyColor = c and Color{r=c.red, g=c.green, b=c.blue, a=255} or nil
      return tag.fromFrame.frameNumber, tag.toFrame.frameNumber, tag.name, tag.aniDir, copyColor
    end)
    if ok and type(first) == "number" and type(last) == "number" and first > 0 and last >= first then
      nodes[#nodes + 1] = {
        name = type(name) == "string" and name ~= "" and name or "Tag",
        from = first, to = last, length = last-first+1,
        index = index, children = {}, aniDir = aniDir, color = color,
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

      for _, child in ipairs(node.children) do
        local direction = M.directionOf(child.name, node.name)
        -- Si un grupo contiene Walk/Run, sus hijos con perspectivas propias son
        -- grupos de animacion, no perspectivas del contenedor.
        if not direction and childGroupHasDirections(child) then
          hasNestedDirectionGroups = true
        else
          -- Los scripts existentes usan el rango interno si una direccion
          -- contiene una sola animacion, por ejemplo Up / U-Walk.
          local range = child
          if #child.children == 1 then
            range = child.children[1]
            direction = direction or M.directionOf(range.name, node.name)
          end
          if direction then recognized = recognized + 1 end
          perspectives[#perspectives + 1] = {
            name = child.name, from = range.from, to = range.to,
            length = range.length, direction = direction, aniDir = range.aniDir,
          }
        end
      end

      if #perspectives >= 2 and (recognized > 0 or not hasNestedDirectionGroups) then
        local base = nodePath(node) .. " [" .. node.from .. "-" .. node.to .. "]"
        labelCounts[base] = (labelCounts[base] or 0) + 1
        local label = base
        if labelCounts[base] > 1 then
          label = label .. " (" .. labelCounts[base] .. ")"
        end
        groups[#groups + 1] = {
          key = label, label = label, name = node.name,
          from = node.from, to = node.to, color = node.color,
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
          sourceName = source.name, aniDir = source.aniDir,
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

function Render.new(spr, perspectives, fixCenter)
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
  local scratch = newRgbImage(spr.width, spr.height)
  local frameBounds = {}
  local minX, minY = spr.width, spr.height
  local maxX, maxY = -1, -1
  local function extend(x, y, w, h)
    minX = math.min(minX, x)
    minY = math.min(minY, y)
    maxX = math.max(maxX, x + w - 1)
    maxY = math.max(maxY, y + h - 1)
  end
  for frameNum, flags in pairs(frames) do
    scratch:clear()
    scratch:drawSprite(spr, frameNum, Point(0, 0))
    local b = scratch:shrinkBounds()
    if b.width > 0 and b.height > 0 then
      frameBounds[frameNum] = {x=b.x,y=b.y,width=b.width,height=b.height}
      if flags.original then
        extend(b.x, b.y, b.width, b.height)
      end
      if flags.mirror then
        extend(spr.width - b.x - b.width, b.y, b.width, b.height)
      end
    end
  end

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
  if perspective.mirrored then
    -- Reflejar respecto al centro del lienzo completo, y despues aplicar
    -- el mismo rectangulo de recorte que para las perspectivas dibujadas.
    local sourceX = self.sprite.width - self.x - self.width
    img:drawSprite(self.sprite, frameNum, Point(-sourceX, -self.y))
    img:flip(FlipType.HORIZONTAL)
  else
    img:drawSprite(self.sprite, frameNum, Point(-self.x, -self.y))
  end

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

local function ringMargin(width,height,positions,model,centerX,centerY,artBounds)
  local margin=math.max(2,math.ceil(math.min(model.width,model.height)*0.08))
  for _,position in ipairs(positions) do
    position.x=position.x+margin
    position.y=position.y+margin
  end
  return {
    width=width+2*margin,height=height+2*margin,positions=positions,
    centerX=(centerX or width/2)+margin,centerY=(centerY or height/2)+margin,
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

function Render.ringLayout(model,perspectives,pad,globalDirectionBounds)
  local count=#perspectives
  local w,h=model.width,model.height
  pad=math.max(0,math.floor(pad or 1))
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
    local rx=math.ceil((w+pad+1)*factor)
    local ry=math.ceil((h+pad+1)*factor)
    local minX,minY,maxX,maxY=math.huge,math.huge,-math.huge,-math.huge
    for i,p in ipairs(normalized) do
      local x=math.floor(rx*p.x+0.5)
      local y=math.floor(ry*p.y+0.5)
      positions[i]={x=x,y=y}
      minX,minY=math.min(minX,x),math.min(minY,y)
      maxX,maxY=math.max(maxX,x+w),math.max(maxY,y+h)
    end
    for _,p in ipairs(positions) do p.x=p.x-minX; p.y=p.y-minY end
    return ringMargin(maxX-minX,maxY-minY,positions,model,nil,nil,artBounds)
  end

  local rx,ry,dx,dy=compactOffsets(w,h,pad,hasDiagonals)
  local offsets={
    N={0,-ry},NE={dx,-dy},E={rx,0},SE={dx,dy},
    S={0,ry},SW={-dx,dy},W={-rx,0},NW={-dx,-dy},
  }
  rx=bringSidesInward(offsets,bounds,rx,dx,hasDiagonals,w,pad)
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
  return ringMargin(width,height,positions,model,centerX,centerY,artBounds)
end

function Render.composeRing(model, perspectives, indices, layout)
  local result = newRgbImage(layout.width, layout.height)
  for i, perspective in ipairs(perspectives) do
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
    local first = render(scenes[1])
    if first.colorMode ~= ColorMode.RGB then
      error("La composición GIF debe estar en modo RGB.")
    end
    local width, height = first.width, first.height
    temporarySprite = Sprite(width, height, ColorMode.RGB)
    local layer = temporarySprite.layers[1]

    for index, scene in ipairs(scenes) do
      local image = index == 1 and first or render(scene)
      if image.colorMode ~= ColorMode.RGB or image.width ~= width or image.height ~= height then
        error("Todos los fotogramas GIF deben tener las mismas dimensiones y modo RGB.")
      end
      if type(scene.duration) ~= "number" or scene.duration <= 0
          or scene.duration ~= scene.duration or scene.duration == math.huge then
        error("Duración de fotograma inválida.")
      end
      local frame = index == 1 and temporarySprite.frames[1] or temporarySprite:newEmptyFrame()
      local old = layer:cel(frame)
      if old then temporarySprite:deleteCel(old) end
      temporarySprite:newCel(layer, frame, image, Point(0, 0))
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
-- Ventana, reproducción y exportación de poses en círculo
--------------------------------------------------------------------------------
local F = {}
local PREF_KEY = "comparador_perspectivas"
local MODE_POSE = "Giro de pose"
local ROTATION_INTERVAL = 0.15
local MODE_PARALLEL = "Animacion paralela"
local NO_GROUP = "(Sin grupos de perspectivas)"
local ALL_GROUP = {key="__all_animations__", name="Todas", label="Todas", all=true}

-- El mismo comando permite cerrar la ventana, como en los otros scripts.
if _G.__COMPARADOR_PERSPECTIVAS_DLG then
  local previous = _G.__COMPARADOR_PERSPECTIVAS_DLG
  if _G.__COMPARADOR_PERSPECTIVAS_SAVE then
    pcall(_G.__COMPARADOR_PERSPECTIVAS_SAVE)
  end
  pcall(function() previous:close() end)
  return
end
if not app.activeSprite then
  return app.alert("Abre un sprite con tags de animacion y subtags de perspectiva.")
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
local legacyBounds = restoreBounds(saved)
local previousBounds = {
  [MODE_POSE]=restoreBounds(saved.rotationBounds) or legacyBounds,
  [MODE_PARALLEL]=restoreBounds(saved.parallelBounds) or legacyBounds,
}
local modeBounds = {}
local initialMode = saved.mode == MODE_PARALLEL and MODE_PARALLEL or MODE_POSE
local lastBounds
local boundsDirty = 0
local ZOOM_LEVELS = {1/256, 1/128, 1/64, 1/32, 1/16, 1/8, 1/4, 1/2, 3/4, 1, 2, 3, 4, 6, 8, 12, 16, 24, 32}
local state = {
  sprite=nil, group=nil, groups={}, perspectives={}, model=nil, layout=nil,
  playlist={}, stable=nil, fixedCenter=saved.fixedCenter == true,
  mode=initialMode,
  mirror=saved.mirror ~= false,
  transparent=saved.transparent == true,
  background=Color{r=tonumber(saved.r) or 125, g=tonumber(saved.g) or 173, b=tonumber(saved.b) or 124, a=255},
  pose=1, maxPose=1, scene=1, scenes={}, elapsed=0, playing=true,
  rotationIndex=1, rotationScenes={}, rotationPlaying=true,
  rotationPingPong=saved.rotationPingPong ~= false,
  altWheelFrames=saved.altWheelFrames ~= false,
  speed=math.max(10, math.min(1000, math.floor((tonumber(saved.speed) or 100) + 0.5))),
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

function F.captureBounds()
  if not readyBounds or closing or not dlg then return false end
  local ok, bounds = pcall(function() return dlg.bounds end)
  if not ok or not bounds or bounds.width < 330 or bounds.height < 250 then return false end
  if not lastBounds or bounds.x ~= lastBounds.x or bounds.y ~= lastBounds.y
      or bounds.width ~= lastBounds.width or bounds.height ~= lastBounds.height then
    lastBounds = Rectangle(bounds.x, bounds.y, bounds.width, bounds.height)
    modeBounds[state.mode] = lastBounds
    boundsDirty = 2
    return true
  end
  return false
end

function F.savePrefs()
  local prefs = allPrefs()
  local entry = {
    mode=state.mode, mirror=state.mirror, transparent=state.transparent,
    rotationPingPong=state.rotationPingPong, fixedCenter=state.fixedCenter,
    altWheelFrames=state.altWheelFrames,
    speed=state.speed,
    r=state.background.red, g=state.background.green, b=state.background.blue,
  }
  if lastBounds then
    entry.x=lastBounds.x; entry.y=lastBounds.y
    entry.w=lastBounds.width; entry.h=lastBounds.height
  end
  local rotationBounds = modeBounds[MODE_POSE]
  local parallelBounds = modeBounds[MODE_PARALLEL]
  if rotationBounds then
    entry.rotationBounds = {x=rotationBounds.x,y=rotationBounds.y,w=rotationBounds.width,h=rotationBounds.height}
  end
  if parallelBounds then
    entry.parallelBounds = {x=parallelBounds.x,y=parallelBounds.y,w=parallelBounds.width,h=parallelBounds.height}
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

function F.frameOrder(p)
  local order = {}
  local backwards = p.aniDir == AniDir.REVERSE or
    (AniDir.PING_PONG_REVERSE ~= nil and p.aniDir == AniDir.PING_PONG_REVERSE)
  local ping = p.aniDir == AniDir.PING_PONG or
    (AniDir.PING_PONG_REVERSE ~= nil and p.aniDir == AniDir.PING_PONG_REVERSE)
  if backwards then
    for i = p.length, 1, -1 do order[#order+1] = i end
    if ping then for i = 2, p.length-1 do order[#order+1] = i end end
  else
    for i = 1, p.length do order[#order+1] = i end
    if ping then for i = p.length-1, 2, -1 do order[#order+1] = i end end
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
function F.makeParallelScenes(perspectives)
  local tracks = {}
  local longest, common, limit = 1, 1, 30000
  for i, perspective in ipairs(perspectives) do
    local order = F.frameOrder(perspective)
    local durations, cycle = {}, 0
    for j, ordinal in ipairs(order) do
      durations[j] = F.frameDuration(perspective, ordinal)
      cycle = cycle + durations[j]
    end
    if #order > 0 then
      tracks[#tracks+1] = {slot=i, order=order, durations=durations, cycle=cycle, index=1, remaining=durations[1]}
      longest = math.max(longest, cycle)
    end
  end
  limit = math.max(limit, longest)
  for _, track in ipairs(tracks) do
    common = common / gcd(common, track.cycle) * track.cycle
    if common > limit then break end
  end
  local horizon = common <= limit and common or longest
  local estimated = 0
  for _, track in ipairs(tracks) do
    estimated = estimated + #track.order * math.ceil(horizon / track.cycle)
  end
  if estimated > 5000 then horizon = longest end
  local warning = horizon ~= common and "Ciclos de distinta duracion; se repite el ciclo mas largo." or nil
  local scenes, elapsed = {}, 0
  while #tracks > 0 and elapsed < horizon do
    local duration, indices = horizon - elapsed, {}
    for i=1,#perspectives do indices[i] = false end
    for _, track in ipairs(tracks) do
      indices[track.slot] = track.order[track.index]
      duration = math.min(duration, track.remaining)
    end
    scenes[#scenes+1] = {indices=indices, duration=duration/1000, time=elapsed}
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

function F.makeRotationScenes()
  local scenes = {}
  for _, entry in ipairs(state.playlist) do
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
    for _, item in ipairs(ordered) do
      local p = item.perspective
      scenes[#scenes+1] = {
        perspective=p, ordinal=state.pose <= p.length and state.pose or false,
        duration=ROTATION_INTERVAL, groupName=entry.group.name,
      }
    end
    -- El ping-pong completa el ciclo de cada tag antes de pasar al siguiente.
    if not state.mirror and state.rotationPingPong then
      for i = #scenes-1, firstScene+1, -1 do
        scenes[#scenes+1] = scenes[i]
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

function F.updateWidgets()
  if not dlg then return end
  updating = true
  local options = F.animationOptions()
  dlg:modify{id="animation", options=options, option=state.group and state.group.label or NO_GROUP}
  dlg:modify{id="export", enabled=state.model ~= nil and #state.scenes > 0}
  dlg:modify{id="exportSheet", enabled=state.model ~= nil and #state.scenes > 0}
  dlg:modify{id="pingpong", visible=state.mode == MODE_POSE, enabled=state.mode == MODE_POSE and not state.mirror}
  local all = state.group and state.group.all
  dlg:modify{id="fixedCenter", visible=state.mode == MODE_PARALLEL,
    enabled=not all, selected=all or state.fixedCenter}
  updating = false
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

function F.stableResources()
  if state.stable and state.stable.mirror == state.mirror then return state.stable end
  local slots, aligned = M.stableSlots(state.groups,state.mirror)
  local flat = {}
  for _, group in ipairs(state.groups) do
    for _, p in ipairs(aligned[group.key]) do
      if not p.absent then flat[#flat+1] = p end
    end
  end
  local model = Render.new(state.sprite,flat,true)
  local bounds = Render.directionBounds(model,flat)
  local first = state.groups[1]
  local layout = Render.ringLayout(model,first and aligned[first.key] or slots,1,bounds)
  state.stable={mirror=state.mirror, slots=slots, aligned=aligned, model=model, layout=layout}
  return state.stable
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
    F.updateWidgets()
    F.repaint()
    return
  end
  local ok, err = pcall(function()
    if state.fixedCenter or group.all then
      local stable = F.stableResources()
      state.model,state.layout = stable.model,stable.layout
      local selected = group.all and state.groups or {group}
      for _, item in ipairs(selected) do
        state.playlist[#state.playlist+1] = {group=item,perspectives=stable.aligned[item.key]}
      end
    else
      local perspectives=M.makePerspectives(group,state.mirror)
      state.model=Render.new(state.sprite,perspectives)
      state.layout=Render.ringLayout(state.model,perspectives,1)
      state.playlist[1]={group=group,perspectives=perspectives}
    end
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
      local scenes, warning = F.makeParallelScenes(entry.perspectives)
      for _, scene in ipairs(scenes) do
        scene.perspectives=entry.perspectives
        scene.groupName=entry.group.name
        state.scenes[#state.scenes+1]=scene
      end
      if warning then state.warning=warning end
    end
    if preserve then
      if #state.scenes > 0 then state.scene = math.max(1, math.min(prevScene, #state.scenes)) end
      if #state.rotationScenes > 0 then state.rotationIndex = math.max(1, math.min(prevRot, #state.rotationScenes)) end
    end
  end)
  if not ok then
    state.model, state.layout = nil, nil
    state.error = tostring(err)
  end
  F.updateWidgets()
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
  local prevScene = state.scene
  local prevRot = state.rotationIndex
  local prevGroupKey = state.group and state.group.key or nil
  F.rebuildGroups(true)
  if state.group and state.group.key == prevGroupKey then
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
  state.sprite, state.group, state.dirtyAt = sprite, nil, nil
  state.viewPan[MODE_POSE]={x=0,y=0}
  state.viewPan[MODE_PARALLEL]={x=0,y=0}
  local frame = app.activeFrame
  state.lastFrameNum = frame and frame.frameNumber or nil
  F.rebuildGroups(false)
  if F.spriteAlive(sprite) then
    pcall(function()
      spriteListener = sprite.events:on("change", function()
        if not closing and not exporting then state.dirtyAt = os.clock() + 0.12 end
      end)
    end)
  end
end

function F.siteChanged()
  if closing or exporting then return end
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
    end
  end
end

function F.sceneImage(scene, useTransparent)
  local artwork
  if scene.perspective then
    -- Conserva el lienzo original y su punto de registro en todas las direcciones.
    artwork = Image(state.sprite.width, state.sprite.height, ColorMode.RGB)
    artwork:clear(0)
    local pose = state.model:get(scene.perspective, scene.ordinal)
    if pose then
      artwork:drawImage(pose, Point(state.model.x, state.model.y), 255, BlendMode.NORMAL)
    end
  else
    artwork = Render.composeRing(state.model, scene.perspectives or state.perspectives, scene.indices, state.layout)
  end
  if useTransparent then return artwork end
  local image = Image(artwork.width, artwork.height, ColorMode.RGB)
  local color = state.background
  image:clear(app.pixelColor.rgba(color.red, color.green, color.blue, 255))
  image:drawImage(artwork, Point(0, 0), 255, BlendMode.NORMAL)
  return image
end

function F.selectAnimation()
  if updating or not dlg then return end
  if dlg.data.animation == ALL_GROUP.label and #state.groups > 0 then
    F.loadGroup(ALL_GROUP,false)
    return
  end
  for _, group in ipairs(state.groups) do
    if group.label == dlg.data.animation then
      F.loadGroup(group, false)
      return
    end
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

function F.defaultWindowBounds(anchor)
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
  local x=anchor and math.max(0,math.min(maxX,math.floor(anchor.x))) or math.floor(maxX/2)
  return Rectangle(x,0,w,h)
end

function F.switchMode(mode)
  if updating or mode == state.mode then return end
  F.captureBounds()
  local previous = lastBounds
  if not previous and dlg then
    pcall(function() previous = dlg.bounds end)
  end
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
    dlg:modify{id="pingpong", visible=mode == MODE_POSE, enabled=mode == MODE_POSE and not state.mirror}
    dlg:modify{id="fixedCenter", visible=mode == MODE_PARALLEL}
    local target = modeBounds[mode] or F.defaultWindowBounds(previousBounds[mode] or previous)
    readyBounds = false
    lastBounds = target
    modeBounds[mode] = target
    boundsDirty = 2
    pcall(function() dlg.bounds = target end)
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

local function contains(x,y,r)
  return r and x>=r.x and y>=r.y and x<r.x+r.width and y<r.y+r.height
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

function F.drawPreview(gc, image, width, height)
  if width<=16 or height<=58 then return end
  local stage=Rectangle(8,30,width-16,height-58)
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
  gc.color=PAL.line
  gc:strokeRect(visible)
end

function F.drawToolbar(gc,width)
  gc.color = PAL.bar
  gc:fillRect(Rectangle(0,0,width,26))
  local x = 4
  F.drawButton(gc,"previous","<",Rectangle(x,4,24,18)); x=x+27
  local playing = (state.mode == MODE_POSE and state.rotationPlaying) or
    (state.mode == MODE_PARALLEL and state.playing)
  F.drawButton(gc,"play",playing and "Pausa" or "Play",Rectangle(x,4,53,18),playing)
  x=x+56
  F.drawButton(gc,"next",">",Rectangle(x,4,24,18)); x=x+28
  local navigation
  if state.mode == MODE_POSE then
    F.drawButton(gc,"prevPersp","P<",Rectangle(x,4,24,18)); x=x+26
    F.drawButton(gc,"nextPersp","P>",Rectangle(x,4,24,18)); x=x+28
    navigation=string.format("F%d/%d",state.pose,state.maxPose)
    local current = state.rotationScenes[state.rotationIndex]
    if current then navigation=navigation.." | "..current.perspective.name end
  else
    x=x+2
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
    end
  end
  local rx=math.max(x+5,width-130)
  local zx=rx+34
  drawText(gc,navigation,x,7,rx-x-4)
  F.drawButton(gc,"refresh","Ref",Rectangle(rx,4,30,18))
  F.drawButton(gc,"zoomOut","-",Rectangle(zx,4,22,18))
  F.drawButton(gc,"zoomReset",string.format("%.2gx",state.viewScale or 1),Rectangle(zx+25,4,42,18),state.viewZoom[state.mode]~=nil)
  F.drawButton(gc,"zoomIn","+",Rectangle(zx+70,4,22,18))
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
  F.drawPreview(gc,F.sceneImage(scene,true),width,height)
  F.drawToolbar(gc,width)

  local info
  if scene.perspective then
    local p = scene.perspective
    info = p.name..(p.mirrored and " (espejo)" or "")..
      (scene.ordinal and string.format(" | F%d/%d",scene.ordinal,p.length) or " | Sin frame")
  else
    local originals, mirrored, missing, unknown=0,0,0,0
    local perspectives = scene.perspectives or state.perspectives
    for i,p in ipairs(perspectives) do
      if not p.absent then
        if p.mirrored then mirrored=mirrored+1 else originals=originals+1 end
        if not p.direction then unknown=unknown+1 end
      end
      if not scene.indices[i] then missing=missing+1 end
    end
    info=string.format("%d originales",originals)
    if mirrored>0 then info=info..string.format(" + %d espejo",mirrored) end
    if missing>0 then info=info..string.format(" | %d sin frame",missing) end
    if unknown>0 then info=info..string.format(" | %d sin direccion conocida",unknown) end
    if state.hover then
      local p=perspectives[state.hover]
      if p then
        local ordinal=scene.indices[state.hover]
        info=p.name..(p.mirrored and " (espejo)" or "")..
          (ordinal and string.format(" | F%d/%d",ordinal,p.length) or " | Sin frame")
      end
    elseif state.warning then
      info=info.." | "..state.warning
    end
  end
  if state.group and state.group.all and scene.groupName then info=scene.groupName.." | "..info end
  drawText(gc,info,6,height-17,width-12,PAL.dim)
end

function F.onMouseDown(ev)
  if contains(ev.x,ev.y,state.zones.previous) then F.step(-1)
  elseif contains(ev.x,ev.y,state.zones.next) then F.step(1)
  elseif contains(ev.x,ev.y,state.zones.prevPersp) then F.stepPerspective(-1)
  elseif contains(ev.x,ev.y,state.zones.nextPersp) then F.stepPerspective(1)
  elseif contains(ev.x,ev.y,state.zones.play) then F.togglePlay()
  elseif contains(ev.x,ev.y,state.zones.refresh) then F.refreshSprites()
  elseif contains(ev.x,ev.y,state.zones.zoomOut) then F.zoomStep(-1)
  elseif contains(ev.x,ev.y,state.zones.zoomIn) then F.zoomStep(1)
  elseif contains(ev.x,ev.y,state.zones.zoomReset) then F.resetZoom()
  elseif contains(ev.x,ev.y,state.stageRect) and state.previewRect and
      (state.previewRect.width>state.stageRect.width or state.previewRect.height>state.stageRect.height) then
    local pan=state.viewPan[state.mode]
    state.zoomDrag={x=ev.x,y=ev.y,panX=pan.x,panY=pan.y}
    state.hover=nil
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
  local rect = state.previewRect
  local hover
  if contains(ev.x,ev.y,rect) and contains(ev.x,ev.y,state.stageRect) and state.layout then
    local sx = (ev.x-rect.x)*state.layout.width/rect.width
    local sy = (ev.y-rect.y)*state.layout.height/rect.height
    local scene=F.currentScene()
    local perspectives=scene and (scene.perspectives or state.perspectives) or {}
    for i,pos in ipairs(state.layout.positions) do
      local perspective=perspectives[i]
      local b=perspective and state.model:perspectiveBounds(perspective)
      if b and sx>=pos.x+b.x and sy>=pos.y+b.y and sx<pos.x+b.x+b.width and sy<pos.y+b.y+b.height then
        hover=i
        break
      end
    end
  end
  if hover~=state.hover then state.hover=hover; F.repaint() end
end

function F.onMouseUp()
  state.zoomDrag=nil
end

function F.onWheel(ev)
  local delta=ev.deltaY or 0
  if delta~=0 and contains(ev.x,ev.y,state.stageRect) then
    if state.mode == MODE_POSE and not state.rotationPlaying and ev.ctrlKey then
      F.stepPerspective(delta>0 and 1 or -1)
    elseif state.altWheelFrames and ev.altKey then
      F.step(delta>0 and 1 or -1)
    else
      F.zoomStep(delta<0 and 1 or -1,ev.x,ev.y)
    end
  end
end

function F.onKeyDown(ev)
  if ev.code=="ArrowLeft" then F.step(-1)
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

function F.tick()
  if closing or exporting or not dlg then return end
  F.siteChanged()
  local now=os.clock()
  if state.dirtyAt and now>=state.dirtyAt then
    state.dirtyAt=nil
    F.refreshSprites()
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
  local picker=Dialog{title="Exportar comparacion GIF"}
  picker:file{id="filename",label="Guardar GIF",filename=filename,save=true,filetypes={"gif"}}
  picker:combobox{id="scale",label="Escala",options={"1x","2x","3x","4x","6x","8x"},option=rotating and "1x" or "2x"}
  picker:label{text=rotating and "Exporta el giro de la pose elegida en el lienzo original." or
    "Exporta las animaciones paralelas en la distribucion circular."}
  picker:button{id="save",text="Guardar GIF"}
  picker:button{id="cancel",text="Cancelar"}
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

function F.exportSpritesheet()
  if not state.group or not F.spriteAlive(state.sprite) then return end
  local name=(state.group.name or "Animacion"):gsub('[<>:"/\\|?*]','_').."_spritesheet.png"
  local filename=name
  pcall(function()
    local folder=F.defaultExportFolder()
    if folder and folder~="" then filename=app.fs.joinPath(folder,name) end
  end)
  local picker=Dialog{title="Exportar Spritesheet"}
  picker:file{id="filename",label="Guardar PNG",filename=filename,save=true,filetypes={"png"}}
  picker:combobox{id="scale",label="Escala",options={"1x","2x","3x","4x","6x","8x"},option="1x"}
  picker:check{id="mirror",label="Perspectivas",text="Completar en espejo",selected=false}
  picker:label{text="Fondo transparente. Cada perspectiva se exporta en una fila."}
  picker:button{id="save",text="Guardar PNG"}
  picker:button{id="cancel",text="Cancelar"}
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
    local model = Render.new(state.sprite, rows)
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
    sheet:saveAs(output)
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
  if capture then F.captureBounds() end
  closing=true
  if playbackTimer then pcall(function() playbackTimer:stop() end) end
  if boundsTimer then pcall(function() boundsTimer:stop() end) end
  F.detachSprite()
  if siteListener then pcall(function() app.events:off(siteListener) end) end
  F.savePrefs()
end

F.bindSprite(app.activeSprite)
for _,mode in ipairs({MODE_POSE,MODE_PARALLEL}) do
  if previousBounds[mode] then modeBounds[mode]=F.defaultWindowBounds(previousBounds[mode]) end
end
lastBounds=modeBounds[state.mode] or F.defaultWindowBounds(legacyBounds)
modeBounds[state.mode]=lastBounds
local options=F.animationOptions()

dlg=Dialog{
  title="Comparador de Perspectivas",
  onclose=function()
    F.finish(false)
    if _G.__COMPARADOR_PERSPECTIVAS_DLG==dlg then
      _G.__COMPARADOR_PERSPECTIVAS_DLG=nil
      _G.__COMPARADOR_PERSPECTIVAS_SAVE=nil
    end
    dlg=nil
  end,
}
dlg:combobox{id="animation",label="Animacion",options=options,option=state.group and state.group.label or NO_GROUP,hexpand=true,onchange=F.selectAnimation}
dlg:canvas{
  id="animColor",width=18,height=16,hexpand=false,vexpand=false,
  onpaint=function(ev)
    local gc=ev.context
    local w,h=gc.width,gc.height
    if state.group and state.group.all and #state.groups > 0 then
      local n=math.min(#state.groups,4)
      local sw=math.max(1,math.floor((w-2)/n))
      for i=1,n do
        gc.color=state.groups[i].color or PAL.button
        local x=1+(i-1)*sw
        local rw=(i==n) and (w-1-x) or sw
        gc:fillRect(Rectangle(x,1,rw,h-2))
      end
    else
      gc.color=(state.group and state.group.color) or PAL.surface
      gc:fillRect(Rectangle(1,1,w-2,h-2))
    end
    gc.color=PAL.line
    gc:strokeRect(Rectangle(0,0,w,h))
  end,
}
dlg:combobox{
  id="mode",label="Modo",options={MODE_POSE,MODE_PARALLEL},option=state.mode,
  onchange=function() F.switchMode(dlg.data.mode) end,
}
dlg:check{
  id="mirror",label="Perspectivas",text="Completar en espejo",selected=state.mirror,
  onclick=function() state.mirror=dlg.data.mirror; F.loadGroup(state.group,true) end,
}
dlg:check{
  id="pingpong",text="Ping-pong",selected=state.rotationPingPong,
  visible=state.mode == MODE_POSE,enabled=state.mode == MODE_POSE and not state.mirror,
  onclick=function()
    if updating or state.mode ~= MODE_POSE or state.mirror then return end
    state.rotationPingPong=dlg.data.pingpong
    state.rotationScenes=F.makeRotationScenes()
    state.rotationIndex,state.elapsed,state.clock=1,0,os.clock()
    F.repaint()
  end,
}
dlg:check{
  id="fixedCenter", text="Centro fijo", visible=state.mode == MODE_PARALLEL,
  selected=state.fixedCenter, enabled=not (state.group and state.group.all),
  onclick=function()
    if updating or (state.group and state.group.all) then return end
    state.fixedCenter=dlg.data.fixedCenter
    F.loadGroup(state.group,true)
  end,
}
dlg:color{id="background",label="Fondo",color=state.background,onchange=function() state.background=dlg.data.background; F.repaint() end}
dlg:check{id="transparent",text="Transparente",selected=state.transparent,onclick=function() state.transparent=dlg.data.transparent; F.repaint() end}
dlg:check{
  id="altWheelFrames",text="Alt+rueda: frames",selected=state.altWheelFrames,
  onclick=function() state.altWheelFrames=dlg.data.altWheelFrames; boundsDirty=2 end,
}
dlg:button{id="export",text="Exportar GIF",enabled=state.model~=nil and #state.scenes>0,onclick=F.exportGif}
dlg:button{id="exportSheet",text="Exportar Spritesheet",enabled=state.model~=nil and #state.scenes>0,onclick=F.exportSpritesheet}
dlg:newrow()
dlg:slider{
  id="speedSlider", label="Velocidad %", min=20, max=400,
  value=math.max(20, math.min(400, state.speed)),
  onchange=function()
    if updating then return end
    local v = tonumber(dlg.data.speedSlider) or 100
    state.speed = math.max(10, math.min(1000, math.floor(v + 0.5)))
    updating = true
    dlg:modify{id="speedInput", text=tostring(state.speed)}
    updating = false
    boundsDirty = 2
  end,
}
dlg:number{
  id="speedInput", text=tostring(state.speed), decimals=0,
  onchange=function()
    if updating then return end
    local v = tonumber(dlg.data.speedInput)
    if not v or v <= 0 then return end
    state.speed = math.max(10, math.min(1000, math.floor(v + 0.5)))
    updating = true
    dlg:modify{id="speedSlider", value=math.max(20, math.min(400, state.speed))}
    updating = false
    boundsDirty = 2
  end,
}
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
if lastBounds then
  dlg:show{wait=false,autoscrollbars=false,bounds=lastBounds}
  pcall(function() dlg.bounds=lastBounds end)
else
  dlg:show{wait=false,autoscrollbars=false}
end

playbackTimer=Timer{interval=0.016,ontick=F.tick}
boundsTimer=Timer{interval=0.15,ontick=function()
  if closing or not dlg then return end
  readyBounds=true
  if not F.captureBounds() and boundsDirty>0 then
    boundsDirty=boundsDirty-1
    if boundsDirty==0 then F.savePrefs() end
  end
end}
playbackTimer:start()
boundsTimer:start()
