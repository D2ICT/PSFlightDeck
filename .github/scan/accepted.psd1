@{
    # Injection Hunter warns about every name that is not fixed text, even when nobody outside the code can choose it.
    # A maintainer read each of these and found it safe. File, Rule and Text must all match, so changed code is reported again.
    Accepted = @(
        @{ File = 'core/FlightDeck.psm1'; Rule = 'InjectionRisk.StaticPropertyInjection'; Text = '$Config.$field'; Reason = 'The field names are fixed text in the line above.' }
        @{ File = 'core/FlightDeck.psm1'; Rule = 'InjectionRisk.StaticPropertyInjection'; Text = '$_.$name'; Reason = 'Reads a report column. The module gives the column names, and the value is only shown.' }
        @{ File = 'core/FlightDeck.psm1'; Rule = 'InjectionRisk.StaticPropertyInjection'; Text = '$item.$name'; Reason = 'Reads a report column, as above. The value is encoded for HTML.' }
        @{ File = 'core/Start-TenantSession.ps1'; Rule = 'InjectionRisk.AddScript'; Text = '$shell.AddScript($Script.ToString())'; Reason = 'Runs a script block of core. The values go in as parameters, not as code.' }
        @{ File = 'core/Start-TenantSession.ps1'; Rule = 'InjectionRisk.AddScript'; Text = '$shell.AddScript($signOut.ToString())'; Reason = 'Runs the sign-out code of core. It has no input.' }
        @{ File = 'core/web/FlightDeck.Web.psm1'; Rule = 'InjectionRisk.StaticPropertyInjection'; Text = '$Data.($parameter.Name)'; Reason = 'Reads a form value. The name comes from config.psd1, and Test-ModuleConfig allows only letters, numbers and _.' }
        @{ File = 'moduleBuilder/ModuleBuilder.psm1'; Rule = 'InjectionRisk.StaticPropertyInjection'; Text = '$Answer.$field'; Reason = 'The field names are fixed text in the same line.' }
        @{ File = 'moduleBuilder/ModuleBuilder.psm1'; Rule = 'InjectionRisk.CommandInjection'; Text = 'ConvertTo-PowerShellText "$($Answer.Name).ps1"'; Reason = 'Calls a function that puts the text in quotes. Test-ModuleName checks the name first.' }
    )
}
