<#
.SYNOPSIS
    NetForge - Professional Network Adapter Management Utility
.DESCRIPTION
    Comprehensive network adapter configuration tool with static IP management,
    DNS control, profile saving, ping/latency monitoring, connection status,
    WiFi info, speed testing, DNS lookup, and extensive customization options.
.NOTES
    Author: NetForge
    Version: 1.59.0
    Requires: Windows PowerShell 5.1+ with Administrator privileges
    Source: built from the files in src\ by tools\Build-NetForge.ps1. Edit src\ and rebuild,
    or edit this file and run tools\Build-NetForge.ps1 -Split.
#>

#Requires -Version 5.1

param(
    [string]$ApplyProfile = "",
    [string]$AdapterName = "",
    [string]$RestoreSnapshot = "",
    [switch]$Silent,
    [switch]$Debug
)

