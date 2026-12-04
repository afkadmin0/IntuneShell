function Get-IntuneStableOrder
{
    # Graph does not guarantee the order of a listing. Processing in a fixed order (oldest first, then ID) keeps file names stable
    # between exports: of two objects with the same name, the first one gets the plain file name.
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline)][AllowNull()]$InputObject)

    begin { $items = New-Object System.Collections.Generic.List[object] }

    process { if ($null -ne $InputObject) { $items.Add($InputObject) } }

    end
    {
        $sorted = $items.ToArray()
        $keys = [string[]]@(foreach ($item in $sorted)
            {
                $created = $item['createdDateTime']
                if ($created -is [datetime]) { $created = $created.ToUniversalTime().ToString('o') }
                '{0}|{1}' -f $created, $item['id']
            })
        if ($sorted.Count -gt 1) { [Array]::Sort([Array]$keys, [Array]$sorted, [System.Collections.IComparer][System.StringComparer]::Ordinal) }
        $sorted
    }
}
