<cfscript>
    // Stray library archive that shipped in releases through 7.6.3 (MasaCMS/MasaCMS#529)
    removeOldFilePath = getDirectoryFromPath(getCurrentTemplatePath()) & "../../../modules/v1/filebrowser/vue-easycm-master.zip";
    if(fileExists(removeOldFilePath)){
       file action="delete" file="#removeOldFilePath#";
    }
</cfscript>
