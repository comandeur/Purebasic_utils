# Purebasic_utils
Utilities for purebasic

Occlusion.pbi example:

'''purebasic

IncludeFile "Occlusion.pbi"

OcclusionInit()
OcclusionAddEntity(0)  ; register blue cube
OcclusionAddEntity(1)  ; register red cube

Repeat
  While WindowEvent() : Wend
  ExamineKeyboard()

  OcclusionBeginFrame()  ; runs all queries, shows/hides entities
  RenderWorld()          ; final render with only visible objects
  FlipBuffers()
Until KeyboardPushed(#PB_Key_Escape)

'''
