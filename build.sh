#!/bin/bash
dotnet publish mcc-src/MinecraftClient/MinecraftClient.csproj \
  -c Release \
  -r linux-x64 \
  --self-contained true \
  --no-restore \
  -m:2 \
  -p:PublishSingleFile=true \
  -p:DebugType=None \
  -p:DebugSymbols=false \
  -o ~/.config/bot-mcc
