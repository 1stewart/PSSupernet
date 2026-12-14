BeforeAll {

    Import-Module $PSScriptRoot\..\..\PSSupernet\PSSupernet.psd1 -Force

}

Describe "ConvertTo-Supernet tests" {

    $BadParameterCases = @(
        @{Value = [PSCustomObject]@{IPAddress = 'abcde'; Tolerance = 0; Format = 'Human' }} # just text
        @{Value = [PSCustomObject]@{IPAddress = 100; Tolerance = 0; Format = 'Human' }} # number
        @{Value = [PSCustomObject]@{IPAddress = $null; Tolerance = 0; Format = 'Human' }} # missing parameter
        @{Value = [PSCustomObject]@{IPAddress = @('192.168.1.0/24','192.168.2.0/24','192.168.3.0/24'); Tolerance = 'A'; Format = 'Human' }} # invalid tolerance parameter
        @{Value = [PSCustomObject]@{IPAddress = @('192.168.1.0/24','192.168.2.0/24','192.168.3.0/24'); Tolerance = -1; Format = 'Human' }} # negative tolerance parameter
        @{Value = [PSCustomObject]@{IPAddress = @('192.168.1.0/24','192.168.2.0/24','192.168.3.0/24'); Tolerance = 0; Format = 'Wrong' }} # invalid Format parameter
    )

    # Result is the expected supernets, Subnets/Differential are checked for the first supernet only
    $ValidValueCases = @(
        @{Name = 'four aligned /24s'; Value = @('10.0.0.0/24','10.0.1.0/24','10.0.2.0/24','10.0.3.0/24');
            Result = @('10.0.0.0/22'); Subnets = @('10.0.0.0/24','10.0.1.0/24','10.0.2.0/24','10.0.3.0/24') }
        @{Name = 'sequential /24s and a gap'; Value = @('192.168.1.0/24','192.168.2.0/24','192.168.3.0/24','192.168.10.0/24');
            Result = @('192.168.1.0/24','192.168.2.0/23','192.168.10.0/24'); Subnets = @('192.168.1.0/24') }
        @{Name = 'subnets with host bits set'; Value = @('10.1.39.34/19','10.1.64.0/19');
            Result = @('10.1.32.0/19','10.1.64.0/19'); Subnets = @('10.1.39.34/19') }
        @{Name = 'sequential /28s'; Value = @('10.0.1.90/28','10.0.1.96/28','10.0.1.112/28');
            Result = @('10.0.1.80/28','10.0.1.96/27'); Subnets = @('10.0.1.90/28') }
        @{Name = 'Wikipedia example'; Value = @('192.168.98.0/24','192.168.99.0/24','192.168.100.0/24','192.168.101.0/24','192.168.102.0/24','192.168.103.0/24','192.168.104.0/24','192.168.105.0/24');
            Result = @('192.168.98.0/23','192.168.100.0/22','192.168.104.0/23'); Subnets = @('192.168.98.0/24','192.168.99.0/24') }
        @{Name = 'halves of a /24'; Value = @('10.0.0.0/25','10.0.0.128/25');
            Result = @('10.0.0.0/24'); Subnets = @('10.0.0.0/25','10.0.0.128/25') }
        @{Name = 'unrelated networks'; Value = @('10.0.0.0/24','99.0.1.0/24');
            Result = @('10.0.0.0/24','99.0.1.0/24'); Subnets = @('10.0.0.0/24') }
        @{Name = 'overlapping subnets'; Value = @('10.0.0.0/16','10.0.1.0/24');
            Result = @('10.0.0.0/16'); Subnets = @('10.0.0.0/16','10.0.1.0/24') }
    )

    It "Given an IP address without a CIDR, it'll warn and treat it as a /32" {
        [array]$Output = ConvertTo-Supernet -IPAddress @('10.0.0.0', '10.0.0.1/32') -WarningVariable Warnings -WarningAction SilentlyContinue
        @($Warnings).Count | Should -Be 1
        $Warnings[0].Message | Should -BeLike '*10.0.0.0*/32*'
        $Output.Supernet | Should -Be '10.0.0.0/31'
        # subnets are listed as they were given
        [string[]]$Output[0].Subnets | Should -Be @('10.0.0.0', '10.0.0.1/32')
    }

    It "Given an IP address without a CIDR down the pipeline, it'll warn and treat it as a /32" {
        [array]$Output = @('192.168.1.10', '192.168.1.11') | ConvertTo-Supernet -WarningVariable Warnings -WarningAction SilentlyContinue
        @($Warnings).Count | Should -Be 2
        $Output.Supernet | Should -Be '192.168.1.10/31'
    }

    It "Given an invalid parameter value, it'll throw" -TestCases $BadParameterCases {
        param (
            $Value
        )
        { ConvertTo-Supernet -IPAddress $Value.IPAddress -Tolerance $Value.Tolerance -Format $Value.Format } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }

    It "Given <Name>, it'll return the expected supernets" -TestCases $ValidValueCases {
        param (
            $Value,
            $Result,
            $Subnets
        )
        [array]$Output = ConvertTo-Supernet -IPAddress $Value
        [string[]]$Output.Supernet | Should -Be $Result
        [string[]]$Output[0].Subnets | Should -Be $Subnets
        $Output.Differential | ForEach-Object { $_ | Should -Be 0 }
    }

    It "Given <Name> in the wrong order, it'll return the expected supernets" -TestCases $ValidValueCases {
        param (
            $Value,
            $Result
        )
        [string[]](ConvertTo-Supernet -IPAddress $($Value | Sort-Object {Get-Random})).Supernet | Should -Be $Result
    }

    It "Given <Name> from the pipeline, it'll return the expected supernets" -TestCases $ValidValueCases {
        param (
            $Value,
            $Result
        )
        [string[]]($Value | ConvertTo-Supernet).Supernet | Should -Be $Result
    }

    It "Given valid values, it'll return the expected properties" {
        (ConvertTo-Supernet -IPAddress @('10.0.0.0/24','10.0.1.0/24') | Get-Member -MemberType NoteProperty).Name | Should -Be @('Differential','Subnets','Supernet')
    }

    It "Given a Tolerance parameter, it'll only merge supernets within it" {
        [string[]](ConvertTo-Supernet -IPAddress @('10.0.1.0/24','10.0.2.0/24') -Tolerance 511).Supernet | Should -Be @('10.0.1.0/24','10.0.2.0/24')
        $Output = ConvertTo-Supernet -IPAddress @('10.0.1.0/24','10.0.2.0/24') -Tolerance 512
        $Output.Supernet | Should -Be '10.0.0.0/22'
        $Output.Differential | Should -Be 512
    }

    It "Given a MaxEntries parameter without a Tolerance, it'll merge until there are that many entries" {
        [array]$Output = ConvertTo-Supernet -IPAddress @('10.0.0.0/24','10.0.2.0/24','10.0.8.0/24','10.0.200.0/24') -MaxEntries 2
        $Output.Count | Should -Be 2
        [string[]]$Output.Supernet | Should -Be @('10.0.0.0/20','10.0.200.0/24')
    }

    It "Given a MaxEntries parameter it can't reach within the Tolerance, it'll warn" {
        [array]$Output = ConvertTo-Supernet -IPAddress @('10.0.0.0/24','10.0.2.0/24','10.0.8.0/24') -MaxEntries 1 -Tolerance 10 -WarningVariable Warnings -WarningAction SilentlyContinue
        $Output.Count | Should -Be 3
        $Warnings | Should -Not -BeNullOrEmpty
    }

    It "Given a large list and a MaxEntries parameter, it'll keep every subnet" {
        [string[]]$Value = @("13.65.25.19/32","13.66.60.119/32","13.66.143.220/30","13.66.202.14/32","13.66.248.225/32","13.66.249.211/32","13.67.10.124/30","13.69.109.132/30","13.71.1.53/32","13.71.36.155/32","13.71.199.112/30","13.73.18.38/32","13.73.24.128/32","13.73.25.229/32","13.73.28.125/32","13.73.109.196/32","13.73.110.148/32","13.73.112.191/32","13.73.116.224/32","13.77.53.216/30","13.77.172.102/32","13.77.183.209/32","13.77.202.164/32","13.78.109.156/30","13.78.128.145/32","13.78.148.178/32","13.78.150.153/32","13.78.150.201/32","13.78.150.208/32","13.78.223.116/32","13.84.49.247/32","13.84.51.172/32","13.84.52.58/32","13.86.221.220/30","13.106.38.142/32","13.106.38.148/32","13.106.54.3/32","13.106.54.19/32","13.106.57.181/32","13.106.57.196/31","20.21.42.88/30","20.36.73.139/32","20.36.73.193/32","20.36.74.214/32","20.36.74.239/32","20.36.75.46/32","20.36.75.50/32","20.38.149.132/30","20.39.53.174/32","20.42.64.36/30","20.43.121.124/30","20.44.17.220/30","20.45.64.137/32","20.45.64.138/32","20.45.64.142/32","20.45.72.89/32","20.45.72.111/32","20.45.75.183/32","20.45.123.236/30","20.48.16.247/32","20.48.21.83/32","20.48.21.242/31","20.48.40.122/32","20.72.27.152/30","20.135.70.51/32","20.135.74.3/32","20.150.172.228/30","20.192.238.124/30","20.193.128.244/32","20.193.129.6/32","20.193.129.126/32","20.193.136.12/32","20.193.136.57/32","20.193.136.59/32","20.193.136.157/32","20.193.136.160/32","20.193.136.214/32","20.193.136.216/31","20.193.136.224/32","20.193.136.239/32","20.193.136.249/32","20.193.137.13/32","20.193.137.14/32","20.193.137.36/32")
        [array]$Output = ConvertTo-Supernet -IPAddress $Value -MaxEntries 20
        $Output.Count | Should -BeLessOrEqual 20
        ($Output.Subnets | Sort-Object) | Should -Be ($Value | Sort-Object)
    }

    It "Given no MergedOnly parameter, it'll retain subnets that weren't combined" {
        [array]$Output = ConvertTo-Supernet -IPAddress @('192.168.2.0/24','192.168.3.0/24','192.168.10.0/24')
        $Output.Count | Should -Be 2
        $Output[1].Subnets | Should -Be '192.168.10.0/24'
        $Output[1].Supernet | Should -Be '192.168.10.0/24'
    }

    It "Given the MergedOnly parameter, it'll remove subnets that weren't combined" {
        [array]$Output = ConvertTo-Supernet -IPAddress @('192.168.2.0/24','192.168.3.0/24','192.168.10.0/24') -MergedOnly
        $Output.Count | Should -Be 1
        $Output[0].Supernet | Should -Be '192.168.2.0/23'
    }

    It "Given the MergedOnly parameter, it won't count a subnet nested inside another as combined" {
        [array]$Output = ConvertTo-Supernet -IPAddress @('192.168.2.0/24','192.168.2.0/25','192.168.10.0/24','192.168.11.0/24') -MergedOnly
        $Output.Count | Should -Be 1
        $Output[0].Supernet | Should -Be '192.168.10.0/23'
    }

    It "Given the MergedOnly parameter, it won't count a subnet with host bits set as combined" {
        [array]$Output = ConvertTo-Supernet -IPAddress @('192.168.2.77/24','192.168.2.0/26') -MergedOnly
        $Output.Count | Should -Be 0
    }

    It "Given the MergedOnly and MaxEntries parameters, it'll keep inexact merges" {
        [array]$Output = ConvertTo-Supernet -IPAddress @('10.0.1.0/24','10.0.2.0/24','10.0.8.0/24') -MaxEntries 2 -MergedOnly
        $Output.Count | Should -Be 1
        $Output[0].Supernet | Should -Be '10.0.0.0/22'
    }

    It "Given the Format parameter JSON, it'll output JSON" {
        $Output = ConvertTo-Supernet -IPAddress @('10.0.0.0/24','10.0.1.0/24') -Format 'JSON' | ConvertFrom-Json
        $Output.Supernet | Should -Be '10.0.0.0/23'
        $Output.Subnets | Should -Be @('10.0.0.0/24','10.0.1.0/24')
    }

    It "Given the Format parameter JSON and one supernet, it'll still output a JSON array" {
        $Output = ConvertTo-Supernet -IPAddress @('10.0.0.0/24','10.0.1.0/24') -Format 'JSON'
        ($Output -join '').Trim() | Should -BeLike '`[*`]'
    }

    It "Given the MaxEntries parameter, Subnets is always an array, even for an unmerged subnet" {
        $Output = ConvertTo-Supernet -IPAddress @('10.0.1.0/24','10.0.2.0/24','10.0.8.0/24') -MaxEntries 2 -Format 'JSON'
        ($Output -join '') | Should -Match '"Subnets":\s*\[\s*"10\.0\.8\.0/24"\s*\]'
    }

    It "Given the Format parameter JSON and no output, it'll output an empty JSON array" {
        $Output = ConvertTo-Supernet -IPAddress @('10.0.0.0/24') -MergedOnly -Format 'JSON'
        ($Output -join '').Trim() | Should -Be '[]'
    }

    It "Given the Format parameter Human, it'll output a human readable object" {
        (ConvertTo-Supernet -IPAddress @('10.0.0.0/24','10.0.1.0/24') -Format 'Human') | Get-Member -Name groupingEntry | Should -Not -BeNullOrEmpty
    }

}
