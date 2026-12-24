# ============================================================================
# RDAP LOOKUP FUNCTIONS
# ============================================================================
function Format-RdapLookupReport {
    param(
        [string]$QueryAddress,
        [pscustomobject]$RdapResponse
    )

    $lines = @()
    $lines += "RDAP lookup: $QueryAddress"
    $lines += ""

    if ($null -eq $RdapResponse) {
        $lines += "No RDAP data returned."
        return ($lines -join "`n")
    }

    if ($RdapResponse.name) { $lines += "Network: $($RdapResponse.name)" }
    if ($RdapResponse.handle) { $lines += "Handle: $($RdapResponse.handle)" }
    if ($RdapResponse.type) { $lines += "Type: $($RdapResponse.type)" }
    if ($RdapResponse.country) { $lines += "Country: $($RdapResponse.country)" }

    $cidrs = @()
    if ($RdapResponse.cidr0_cidrs) {
        foreach ($cidr in $RdapResponse.cidr0_cidrs) {
            if ($cidr.v4prefix) { $cidrs += "$($cidr.v4prefix)/$($cidr.length)" }
            if ($cidr.v6prefix) { $cidrs += "$($cidr.v6prefix)/$($cidr.length)" }
        }
    }
    if ($cidrs.Count -gt 0) { $lines += "CIDR: $($cidrs -join ', ')" }

    if ($RdapResponse.entities) {
        foreach ($entity in $RdapResponse.entities) {
            $roles = if ($entity.roles) { ($entity.roles -join ", ") } else { "" }
            $entityName = ""
            if ($entity.vcardArray -and $entity.vcardArray.Count -ge 2) {
                foreach ($field in $entity.vcardArray[1]) {
                    if ($field[0] -eq "fn") { $entityName = [string]$field[3] }
                }
            }
            if ($entityName -or $roles) {
                $lines += "Entity: $entityName [$roles]"
            }
        }
    }

    return ($lines -join "`n")
}

