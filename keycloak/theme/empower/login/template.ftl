<#macro registrationLayout bodyClass="" displayInfo=false displayMessage=true displayRequiredFields=false>
<!DOCTYPE html>
<html lang="${lang}"<#if realm.internationalizationEnabled> dir="${(locale.rtl)?then('rtl','ltr')}"</#if>>

<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="robots" content="noindex, nofollow">
    <title>${msg("loginTitle",(realm.displayName!''))}</title>
    <link rel="icon" href="${url.resourcesPath}/img/empower-logo.svg" />
    <link href="https://fonts.googleapis.com/css?family=Montserrat:400,500,600,700&display=swap" rel="stylesheet" />
    <#if properties.styles?has_content>
        <#list properties.styles?split(' ') as style>
            <link href="${url.resourcesPath}/${style}" rel="stylesheet" />
        </#list>
    </#if>
    <script src="${url.resourcesPath}/js/menu-button-links.js" type="module"></script>
    <#if scripts??>
        <#list scripts as script>
            <script src="${script}" type="text/javascript"></script>
        </#list>
    </#if>
    <script type="module">
        import { startSessionPolling } from "${url.resourcesPath}/js/authChecker.js";
        startSessionPolling("${url.ssoLoginInOtherTabsUrl?no_esc}");
    </script>
</head>

<body class="empower-login ${bodyClass}" data-page-id="login-${pageId}">
<div class="split">

    <aside class="pane-brand">
        <div class="brand-copy">
            <h2 class="brand-title">${msg("empowerHeroTitle")}</h2>
            <p class="compliance">
                <span>SGHI is compliant with the GDPR and Kenyan Data Protection Act 2019. To learn more about how collect, keep, and</span>
                <span>process your private information, please view our
                    <a href="https://www.savannahghi.org/privacy-policy" target="_blank" rel="noopener">privacy policy</a>
                    and
                    <a href="https://www.savannahghi.org/sghitermsofservice" target="_blank" rel="noopener">terms of service</a>
                </span>
            </p>
        </div>
        <img class="brand-art" src="${url.resourcesPath}/img/health-pros.svg" alt="" />
    </aside>

    <main class="pane-form">
        <#if realm.internationalizationEnabled && locale.supported?size gt 1>
            <div class="locale" id="kc-locale">
                <div id="kc-locale-wrapper">
                    <div id="kc-locale-dropdown" class="menu-button-links">
                        <button tabindex="1" id="kc-current-locale-link" aria-label="${msg("languages")}"
                                aria-haspopup="true" aria-expanded="false" aria-controls="language-switch1">${locale.current}</button>
                        <ul role="menu" tabindex="-1" aria-labelledby="kc-current-locale-link" id="language-switch1" class="locale-list">
                            <#assign i = 1>
                            <#list locale.supported as l>
                                <li role="none"><a role="menuitem" id="language-${i}" href="${l.url}">${l.label}</a></li>
                                <#assign i++>
                            </#list>
                        </ul>
                    </div>
                </div>
            </div>
        </#if>

        <div class="form-column">
            <div class="logos">
                <img class="logo-empower" src="${url.resourcesPath}/img/empower-logo.svg" alt="Empower" />
                <img class="logo-nci" src="${url.resourcesPath}/img/nci-logo.svg" alt="National Cancer Institute of Kenya" />
            </div>

            <h1 id="kc-page-title"><#nested "header"></h1>
            <#if pageId == "login">
                <p class="slogan">${msg("empowerSlogan")}</p>
            </#if>

            <#if displayRequiredFields>
                <div class="required-hint"><span class="required">*</span> ${msg("requiredFields")}</div>
            </#if>

            <#if auth?has_content && auth.showUsername() && !auth.showResetCredentials()>
                <div id="kc-username">
                    <label id="kc-attempted-username">${auth.attemptedUsername}</label>
                    <a id="reset-login" href="${url.loginRestartFlowUrl}" aria-label="${msg("restartLoginTooltip")}">
                        <span class="kc-tooltip-text">${msg("restartLoginTooltip")}</span>
                    </a>
                </div>
            </#if>

            <#if displayMessage && message?has_content && (message.type != 'warning' || !isAppInitiatedAction??)>
                <div class="alert alert-${message.type}">
                    <span>${kcSanitize(message.summary)?no_esc}</span>
                </div>
            </#if>

            <div id="kc-content">
                <div id="kc-content-wrapper">
                    <#nested "form">

                    <#if auth?has_content && auth.showTryAnotherWayLink()>
                        <form id="kc-select-try-another-way-form" action="${url.loginAction}" method="post">
                            <input type="hidden" name="tryAnotherWay" value="on"/>
                            <a href="#" id="try-another-way"
                               onclick="document.forms['kc-select-try-another-way-form'].requestSubmit();return false;">${msg("doTryAnotherWay")}</a>
                        </form>
                    </#if>

                    <#nested "socialProviders">

                    <#if displayInfo>
                        <div id="kc-info"><div id="kc-info-wrapper"><#nested "info"></div></div>
                    </#if>
                </div>
            </div>
        </div>
    </main>
</div>
<script>
    // The app's own login shows placeholders inside both fields.
    (function () {
        var u = document.getElementById('username');
        if (u) u.placeholder = '${msg("empowerEmailPlaceholder")}';
        var p = document.getElementById('password');
        if (p) p.placeholder = '${msg("empowerPasswordPlaceholder")}';
    })();
</script>
</body>
</html>
</#macro>
