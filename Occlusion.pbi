; ============================================================
; Occlusion.pbi - Hi-Z Style Double Pass Occlusion Culling
;                 Library for PureBasic / OGRE Engine
;
; Technique:
;   Pass 1 (Query Pass) - Depth only, no color/depth write
;     For each registered entity, renders its bounding box
;     proxy against the PREVIOUS frame's depth buffer.
;     Counts visible samples via OpenGL occlusion query.
;     Cost: very cheap (N tiny invisible renders)
;
;   Pass 2 (Render Pass) - Full normal render
;     Only entities whose proxy passed the depth test
;     are shown. Fully occluded entities are skipped.
;
; Usage:
;   IncludeFile "Occlusion.pbi"
;   OcclusionInit()                  ; call once after OpenWindowedScreen()
;   OcclusionAddEntity(entityID)     ; register entity, auto-creates proxy
;   In loop:
;     OcclusionBeginFrame()          ; runs all queries, shows/hides entities
;     RenderWorld()                  ; final render, occluded objects skipped
;     FlipBuffers()
;   OcclusionRemoveEntity(entityID)  ; cleanup when done with entity
; ============================================================

Import "opengl32.lib"
  wglGetProcAddress(name.p-ascii)
  glColorMask(r.b, g.b, b.b, a.b)
  glDepthMask(flag.b)
EndImport

Prototype proto_glGenQueries(n.i, ids.i)
Prototype proto_glBeginQuery(target.i, id.i)
Prototype proto_glEndQuery(target.i)
Prototype proto_glGetQueryObjectuiv(id.i, pname.i, params.i)

Global Occlusion_glGenQueries.proto_glGenQueries
Global Occlusion_glBeginQuery.proto_glBeginQuery
Global Occlusion_glEndQuery.proto_glEndQuery
Global Occlusion_glGetQueryObjectuiv.proto_glGetQueryObjectuiv

#Occlusion_GL_SAMPLES_PASSED = 35092
#Occlusion_GL_QUERY_RESULT   = 34918

; Internal structure for each registered entity
Structure OcclusionEntity
  entityID.i
  proxyEntityID.i
  proxyMeshID.i
  queryID.i
  visible.i
EndStructure

; Internal list of registered entities
Global NewList OcclusionEntities.OcclusionEntity()

; Proxy IDs start at 10000 to avoid conflicts with user entities
Global Occlusion_NextID.i = 10000

; -------------------------------------------------------
; OcclusionInit()
; Call once after OpenWindowedScreen()
; -------------------------------------------------------
Procedure OcclusionInit()
  Occlusion_glGenQueries        = wglGetProcAddress("glGenQueries")
  Occlusion_glBeginQuery        = wglGetProcAddress("glBeginQuery")
  Occlusion_glEndQuery          = wglGetProcAddress("glEndQuery")
  Occlusion_glGetQueryObjectuiv = wglGetProcAddress("glGetQueryObjectuiv")
EndProcedure

; -------------------------------------------------------
; OcclusionAddEntity(entityID)
; Register an entity for occlusion testing
; Auto-creates a proxy bounding box
; -------------------------------------------------------
Procedure OcclusionAddEntity(entityID.i)
  Protected minX.f, maxX.f, minY.f, maxY.f, minZ.f, maxZ.f
  Protected sX.f, sY.f, sZ.f
  Protected cX.f, cY.f, cZ.f
  Protected proxyMesh.i, proxyEntity.i
  Protected queryID.i

  ; Get world bounding box of entity
  minX = EntityBoundingBox(entityID, #PB_Entity_MinBoundingBoxX)
  maxX = EntityBoundingBox(entityID, #PB_Entity_MaxBoundingBoxX)
  minY = EntityBoundingBox(entityID, #PB_Entity_MinBoundingBoxY)
  maxY = EntityBoundingBox(entityID, #PB_Entity_MaxBoundingBoxY)
  minZ = EntityBoundingBox(entityID, #PB_Entity_MinBoundingBoxZ)
  maxZ = EntityBoundingBox(entityID, #PB_Entity_MaxBoundingBoxZ)

  ; Compute size and center
  sX = maxX - minX
  sY = maxY - minY
  sZ = maxZ - minZ
  cX = (minX + maxX) * 0.5
  cY = (minY + maxY) * 0.5
  cZ = (minZ + maxZ) * 0.5

  ; Create proxy mesh and entity using unique IDs
  proxyMesh   = Occlusion_NextID
  proxyEntity = Occlusion_NextID
  Occlusion_NextID + 1

  CreateCube(proxyMesh, 1.0)  ; unit cube, we scale it to match bounding box
  CreateEntity(proxyEntity, MeshID(proxyMesh), #PB_Material_None)
  ScaleEntity(proxyEntity, sX, sY, sZ)
  MoveEntity(proxyEntity, cX, cY, cZ, #PB_Absolute)
  HideEntity(proxyEntity, #True)  ; invisible by default

  ; Create OpenGL query for this entity
  Occlusion_glGenQueries(1, @queryID)

  ; Register in list
  AddElement(OcclusionEntities())
  OcclusionEntities()\entityID      = entityID
  OcclusionEntities()\proxyEntityID = proxyEntity
  OcclusionEntities()\proxyMeshID   = proxyMesh
  OcclusionEntities()\queryID       = queryID
  OcclusionEntities()\visible       = 1
EndProcedure

; -------------------------------------------------------
; OcclusionBeginFrame()
; Call BEFORE final RenderWorld() each frame
; Runs one depth query per entity (all cheap, no color/depth write)
; Then shows/hides real entities based on results
; -------------------------------------------------------
Procedure OcclusionBeginFrame()
  Protected result.l

  glColorMask(0, 0, 0, 0)
  glDepthMask(0)

  ; Hide all real entities
  ForEach OcclusionEntities()
    HideEntity(OcclusionEntities()\entityID, #True)
    HideEntity(OcclusionEntities()\proxyEntityID, #True)
  Next

  ; One query pass per entity proxy
  ForEach OcclusionEntities()
    HideEntity(OcclusionEntities()\proxyEntityID, #False)
    Occlusion_glBeginQuery(#Occlusion_GL_SAMPLES_PASSED, OcclusionEntities()\queryID)
    RenderWorld()  ; cheap: no color, no depth write, just one proxy box
    Occlusion_glEndQuery(#Occlusion_GL_SAMPLES_PASSED)
    HideEntity(OcclusionEntities()\proxyEntityID, #True)

    ; Read result immediately
    Occlusion_glGetQueryObjectuiv(OcclusionEntities()\queryID, #Occlusion_GL_QUERY_RESULT, @result)
    If result > 0
      OcclusionEntities()\visible = 1
    Else
      OcclusionEntities()\visible = 0
    EndIf
  Next

  glDepthMask(1)
  glColorMask(1, 1, 1, 1)

  ; Show only visible real entities for the final render
  ForEach OcclusionEntities()
    If OcclusionEntities()\visible
      HideEntity(OcclusionEntities()\entityID, #False)
    Else
      HideEntity(OcclusionEntities()\entityID, #True)
    EndIf
  Next
EndProcedure

; -------------------------------------------------------
; OcclusionIsVisible(entityID)
; Returns 1 if visible, 0 if occluded
; -------------------------------------------------------
Procedure OcclusionIsVisible(entityID.i)
  ForEach OcclusionEntities()
    If OcclusionEntities()\entityID = entityID
      ProcedureReturn OcclusionEntities()\visible
    EndIf
  Next
  ProcedureReturn 1  ; default visible if not registered
EndProcedure

; -------------------------------------------------------
; OcclusionRemoveEntity(entityID)
; Unregister an entity and clean up its proxy
; -------------------------------------------------------
Procedure OcclusionRemoveEntity(entityID.i)
  ForEach OcclusionEntities()
    If OcclusionEntities()\entityID = entityID
      FreeEntity(OcclusionEntities()\proxyEntityID)
      FreeMesh(OcclusionEntities()\proxyMeshID)
      DeleteElement(OcclusionEntities())
      Break
    EndIf
  Next
EndProcedure