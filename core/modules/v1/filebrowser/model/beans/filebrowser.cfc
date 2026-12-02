component
	entityname="filebrowser"
	extends="mura.bean.bean"
	displayname="Mura File Browser"
	table="m_filebrowser"
	public="true"
	{
	property name="filebrowserid" default="" required=true fieldtype="id" orderno="-100000" rendertype="textfield" displayname="filebrowserid" html=false datatype="char" length="35" nullable=false pos="0";

	private function getBaseFileDir( siteid,resourcePath ) {
		arguments.resourcePath == "" ? "User_Assets" : arguments.resourcePath;

		var pathRoot = "";
		var m=getBean('$').init(arguments.siteid);
		var currentSite = application.settingsManager.getSite(arguments.siteid);

		if(arguments.resourcePath == "Site_Files") {
			pathRoot = currentSite.getIncludePath();
		}
		else if(arguments.resourcePath == "Application_Root") {
			pathRoot = "/murawrm";
		}
		else {
			pathRoot = currentSite.getAssetDir() & '/assets';
		}

		return pathRoot;
	}

	private function getBaseResourcePath( siteid,resourcePath,complete=1 ) {
		arguments.resourcePath == "" ? "User_Assets" : arguments.resourcePath;

		var pathRoot = "";
		var m=getBean('$').init(arguments.siteid);
		var currentSite = application.settingsManager.getSite(arguments.siteid);

		if(arguments.resourcePath == "Site_Files") {
			pathRoot = currentSite.getAssetPath(complete=arguments.complete);
		}
		else if(arguments.resourcePath == "Application_Root") {
			pathRoot = currentSite.getRootPath(complete=arguments.complete);
		}
		else {
			if(isValid('URL', application.configBean.getAssetPath())) {
				// Use FilePoolID (not siteid) so a shared File Pool resolves to the
				// pool owner's storage - see settingsBean.getFilePoolID(), which
				// defaults to the site's own siteid when no pool is shared.
				pathRoot = application.configBean.getAssetPath() & '/' & currentSite.getFilePoolID() & '/assets';
			}
			else {
				pathRoot = currentSite.getFileAssetPath(complete=arguments.complete) & '/assets';
			}
		}

		return pathRoot;
	}

	// Describes a file or folder for filebrowser events; call it before the item
	// is deleted. Uses getFileInfo() when the item is on local disk, otherwise
	// (a cloud storage backend) the storage listing, which every backend supports.
	private struct function getItemInfo( required string path ) {
		var info = {};

		if(fileExists(arguments.path) || directoryExists(arguments.path)) {
			info = getFileInfo(arguments.path);
		} else {
			var name = getFileFromPath(arguments.path);
			var parent = getDirectoryFromPath(arguments.path);
			info = { name: name, path: arguments.path, parent: parent };

			var rs = getBean('fileWriter').getDirectoryList(directory=parent, filter=name, type="all");
			if(rs.recordCount) {
				// Same values getFileInfo() uses.
				info['type'] = rs.type[1] == "Dir" ? "directory" : "file";
				info['size'] = rs.size[1];
				info['lastModified'] = rs.datelastmodified[1];
			}
		}

		info['filePath'] = arguments.path;
		return info;
	}

	private any function checkPerms( siteid,context,resourcePath )  {
		var m=getBean('$').init(arguments.siteid);
		var permission = {message: '',success: 0};

		// context: upload,edit,write,delete,rename,addFolder,browse
		// resourcePath: User_Assets,Site_Files,Application_Root

		if ( !m.getBean('permUtility').getModulePerm('00000000000000000000000000000000000',arguments.siteid) ) {
			permission.message = "Permission Denied";
			return permission;
		}

		if(arguments.resourcePath != 'User_Assets' && !m.getCurrentUser().isSuperUser()){
			permission.message = "Permission Denied";
			return permission;
		}

		permission.success = 1;
		return permission;
	}

	remote any function resize( resourcePath,file,dimensions,method,entityname,completepath,fieldnames,siteid,csrf_token,csrf_token_expires) {
		var m=getBean('$').init(arguments.siteid);

		if(!m.validateCSRFTokens(context='resize')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'editimage',resourcePath);
		var response = { success: 0 };

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		if(isJSON(arguments.file)) {
			arguments.file = deserializeJSON(arguments.file);
		}
		if(isJSON(arguments.dimensions)) {
			arguments.dimensions = deserializeJSON(arguments.dimensions);
		}

		response.args = arguments;

		var currentSite = application.settingsManager.getSite(arguments.siteid);
		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var tempDir = m.globalConfig().getTempDir();
		var timage = replace(createUUID(),"-","","all");
		var delim = rereplace(baseFilePath,".*\/","");
		var filePath = baseFilePath & rereplace(arguments.file.url,".*?#delim#","");
		var response = {};

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			throw(message="File path illegal");
		}

		var fw = getBean('fileWriter');
		var localPath = fw.resolveToLocal(conditionalExpandPath(filePath));
		try {
			var sourceImage = ImageNew(localPath);
		} finally {
			fw.releaseLocal(localPath);
		}

		if(arguments.dimensions.aspect eq "within") {
			if(!isNumeric(arguments.dimensions.width) || !isNumeric(arguments.dimensions.height) || arguments.dimensions.width < 1 || arguments.dimensions.height < 1) {
				var rb = getResourceBundle(arguments.siteid);
				response.message = rb['filebrowser.dimensionsrequired'];
				return response;
			}
			ImageScaleToFit(sourceImage,int(arguments.dimensions.width),int(arguments.dimensions.height));
		}
		else if(arguments.dimensions.aspect eq "height") {
			if(!isNumeric(arguments.dimensions.height) || arguments.dimensions.height < 1) {
				var rb = getResourceBundle(arguments.siteid);
				response.message = rb['filebrowser.dimensionsrequired'];
				return response;
			}
			response.stuff = "HEIGHT!";
			ImageResize(sourceImage,'',int(arguments.dimensions.height),'');
		}
		else if(arguments.dimensions.aspect eq "width") {
			if(!isNumeric(arguments.dimensions.width) || arguments.dimensions.width < 1) {
				var rb = getResourceBundle(arguments.siteid);
				response.message = rb['filebrowser.dimensionsrequired'];
				return response;
			}
			response.stuff = "WIDTH!";
			ImageResize(sourceImage,int(arguments.dimensions.width),'');
		}
		else {
			if(!isNumeric(arguments.dimensions.width) || !isNumeric(arguments.dimensions.height) || arguments.dimensions.width < 1 || arguments.dimensions.height < 1) {
				var rb = getResourceBundle(arguments.siteid);
				response.message = rb['filebrowser.dimensionsrequired'];
				return response;
			}
			response.stuff = "BARF";
			ImageResize(sourceImage,int(arguments.dimensions.width),int(arguments.dimensions.height),'highestQuality');
		}

		var sourceImageInfo = imageInfo(sourceImage);
		var tempFile = tempDir & timage & "." & arguments.file.ext;
		ImageWrite(sourceImage, tempFile);
		fw.writeFromLocal(tempFile, conditionalExpandPath(filePath));

		response.info = imageInfo(sourceImage);
		response.success = 1;

		var info = {};
		info['filePath'] = filePath;
		m.event('fileBrowser',info).announceEvent('onAfterFileResize');

		return response;
	}

	remote any function duplicate( resourcePath,file,method,entityname,directory,completepath,siteid,fieldnames,csrf_token,csrf_token_expires) {
		var m=getBean('$').init(arguments.siteid);

		if(!m.validateCSRFTokens(context='duplicate')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'duplicate',resourcePath);
		var response = { success: 0 };

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		if(isJSON(arguments.file)) {
			arguments.file = deserializeJSON(arguments.file);
		}

		var currentSite = application.settingsManager.getSite(arguments.siteid);
		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var tempDir = m.globalConfig().getTempDir();
		var timage = replace(createUUID(),"-","","all");
		var delim = rereplace(baseFilePath,".*\/","");
		var filePath = baseFilePath & rereplace(arguments.file.url,".*?#delim#","");
		var destination = replace(filePath,".#arguments.file.ext#","-copy1.#arguments.file.ext#");
		var version = 1;

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			throw(message="File path illegal");
		}

		var fw = getBean('fileWriter');
		var localPath = fw.resolveToLocal(conditionalExpandPath(filePath));
		try {
			var sourceImage = ImageNew(localPath);
		} finally {
			fw.releaseLocal(localPath);
		}

		while(fw.checkFileExists(destination)) {
			version++;
			destination = replace(filePath,".#arguments.file.ext#","-copy#version#.#arguments.file.ext#");
		}

		var tempFile = tempDir & timage & "." & arguments.file.ext;
		ImageWrite(sourceImage, tempFile);
		fw.writeFromLocal(tempFile, conditionalExpandPath(destination));

		var info = {};
		info['filePath'] = destination;
		m.event('fileBrowser',info).announceEvent('onAfterFileDuplicate');

		response.success = 1;
		return response;
	}

	remote any function rotate( resourcePath,file,direction,method,entityname,siteid,completepath,fieldnames,csrf_token,csrf_token_expires) {
		var m=getBean('$').init(arguments.siteid);

		if(!m.validateCSRFTokens(context='rotate')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'editimage',resourcePath);
		var response = { success: 0 };

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		if(isJSON(arguments.file)) {
			arguments.file = deserializeJSON(arguments.file);
		}

		var currentSite = application.settingsManager.getSite(arguments.siteid);
		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var tempDir = m.globalConfig().getTempDir();
		var timage = replace(createUUID(),"-","","all");
		var delim = rereplace(baseFilePath,".*\/","");
		var filePath = baseFilePath & rereplace(arguments.file.url,".*?#delim#","");
		var response = {};
		var rotation = 90;

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			throw(message="File path illegal");
		}

		if(arguments.direction eq "counterclock") {
			rotation = -90;
		}

		var fw = getBean('fileWriter');
		var localPath = fw.resolveToLocal(conditionalExpandPath(filePath));
		try {
			var sourceImage = ImageNew(localPath);
		} finally {
			fw.releaseLocal(localPath);
		}
		var sourceImageInfo = imageInfo(sourceImage);
		ImageRotate(sourceImage,int(sourceImageInfo.width/2),int(sourceImageInfo.height/2),rotation);

		var tempFile = tempDir & timage & "." & arguments.file.ext;
		ImageWrite(sourceImage, tempFile);
		fw.writeFromLocal(tempFile, conditionalExpandPath(filePath));

		var info = {};
		info['filePath'] = filePath;
		m.event('fileBrowser',info).announceEvent('onAfterFileRotate');

		response.info = imageInfo(sourceImage);
		response.success = 1;
		return response;

	}

	remote any function processCrop( resourcePath,file,crop,size,method,entityname,completepath,fieldnames,siteid,csrf_token,csrf_token_expires ) {
		var m=getBean('$').init(arguments.siteid);

		if(!m.validateCSRFTokens(context='processCrop')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'editimage',arguments.resourcePath);

		var response = { success: 0};

		if(isJSON(arguments.file)) {
			arguments.file = deserializeJSON(arguments.file);
		}

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var currentSite = application.settingsManager.getSite(arguments.siteid);
		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var tempDir = m.globalConfig().getTempDir();
		var timage = replace(createUUID(),"-","","all");
		var response = {};
		var delim = rereplace(baseFilePath,".*\/","");
		var filePath = baseFilePath & rereplace(arguments.file.url,".*?#delim#","");

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			throw(message="File path illegal");
		}

		if(isJSON(arguments.file)) {
			arguments.file = deserializeJSON(arguments.file);
		}
		if(isJSON(arguments.crop)) {
			arguments.crop = deserializeJSON(arguments.crop);
		}
		if(isJSON(arguments.size)) {
			arguments.size = deserializeJSON(arguments.size);
		}

		var fw = getBean('fileWriter');
		var localPath = fw.resolveToLocal(conditionalExpandPath(filePath));
		var tempFile1 = tempDir & timage & "." & arguments.file.ext;
		try {
			var sourceImage = ImageNew(localPath);

			ImageScaleToFit(sourceImage,size.width,size.height,"highestPerformance");
			ImageWrite(sourceImage, tempFile1);
			var workImage = ImageNew(tempFile1);
			sourceImage = ImageNew(localPath);
		} finally {
			fw.releaseLocal(localPath);
			if(fileExists(tempFile1)) {
				fileDelete(tempFile1);
			}
		}

		var workImageInfo = imageInfo(workImage);
		var sourceImageInfo = imageInfo(sourceImage);
		var aspect = 1;

		if(workImageInfo.width != sourceImageInfo.width) {
			aspect = floor(sourceImageInfo.width/workImageInfo.width*1000)/1000;
		}
		else if(workImageInfo.height != sourceImageInfo.height) {
			aspect = floor(sourceImageInfo.height/workImageInfo.height*1000)/1000;
		}

		// BoxLang's ImageCrop() only takes whole pixels; Lucee and ACF truncate fractions the same way.
		ImageCrop(sourceImage,int(arguments.crop.x*aspect),int(arguments.crop.y*aspect),int(arguments.crop.width*aspect),int(arguments.crop.height*aspect));
		var tempFile2 = tempDir & timage & "_crop." & arguments.file.ext;
		ImageWrite(sourceImage, tempFile2);
		fw.writeFromLocal(tempFile2, conditionalExpandPath(filePath));
		var croppedLocalPath = fw.resolveToLocal(conditionalExpandPath(filePath));
		try {
			workImage = ImageNew(croppedLocalPath);
		} finally {
			fw.releaseLocal(croppedLocalPath);
		}

		response.info = imageInfo(workImage);
		response.aspect = aspect;

		var info = {};
		info['filePath'] = filePath;
		m.event('fileBrowser',info).announceEvent('onAfterFileCrop');

		response.success = 1;
		return response;
	}

	remote any function ckeditor_quick_upload( siteid,directory,formData,resourcePath,method,entityname,completepath,fieldnames,uploadfiles,csrf_token,csrf_token_expires) {
		arguments.siteid == "" ? "default" : arguments.siteid;

		var m=getBean('m').init(arguments.siteid);

		// CKEditor protects uploads with a double-submit cookie: it sends the
		// ckCsrfToken field and sets a matching ckCsrfToken cookie on the same
		// origin. A cross-site request cannot read that cookie, so it cannot
		// forge a matching field. Reject unless both are present and equal.
		var sentCSRF = structKeyExists(arguments,'ckcsrftoken') ? arguments.ckcsrftoken : '';
		var cookieCSRF = structKeyExists(cookie,'ckcsrftoken') ? cookie.ckcsrftoken : '';

		if(!len(sentCSRF) || !len(cookieCSRF) || compare(sentCSRF,cookieCSRF) != 0) {
			return serializeJSON({
				"uploaded": 0,
				"error": {
					"message": "Invalid CSRF token."
				}
			});
		}

		arguments.siteid == "" ? "default" : arguments.siteid;
		var m=getBean('m').init(arguments.siteid);

		arguments.directory = arguments.directory == "" ? "" : arguments.directory;
		arguments.directory = rereplace(arguments.directory,"\\",application.configBean.getFileDelim(),"all");

		// hasrestrictedfiles

		var permission = checkPerms(arguments.siteid,'upload',resourcePath);
		var response = { success: 0,failed: [],saved: []};

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return serializeJSON({
				"uploaded": 0,
				"error": {
					"message": "Not allowed."
				}
			});
		}

		var currentSite = application.settingsManager.getSite(arguments.siteid);
		var pathRoot = currentSite.getAssetPath() & '/assets#arguments.directory#';

		var allowedExtensions = m.getBean('configBean').getFMAllowedExtensions();
		var tempDir = m.globalConfig().getTempDir();

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");

		//if(!isPathLegal(arguments.siteid,arguments.resourcepath,conditionalExpandPath(filePath))){
		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			return serializeJSON({
				"uploaded": 0,
				"error": {
					"message": "Illegal file path."
				}
			});
		}

		if(getBean('configBean').getCompiler()=='Adobe'){
			var item = fileUpload(tempDir,'','',"MakeUnique");
		} else {
			var item = fileUpload(tempDir,'','',"Overwrite");
		}

		// fix for . in filename
		var namePostFix = replace(item.clientfile,"~","","all");
		namePostFix = rereplace(namePostFix,"\.(.[^\.]*)$","~\1");
		var dotDelimArray = listToArray(namePostFix,'~');
		var newFileName = dotDelimArray[1]  & dateTimeFormat( item.timecreated,'yyyymmddhhnnss'  ) & '.'  & dotDelimArray[arrayLen(dotDelimArray)];

		var fw = getBean('fileWriter');

		if(listFindNoCase(allowedExtensions,item.serverfileext)) {
			var existingFile = conditionalExpandPath(filePath) & m.globalConfig().getFileDelim() & item.serverfile;
			if(fw.checkFileExists(existingFile)) {
				fw.deleteFile(existingFile);
			}
			if(!fw.checkDirectoryExists(conditionalExpandPath(filePath))){
				fw.createDir(directory=conditionalExpandPath(filePath));
			}
			//moving and renaming file
			var safePostFix = listToArray(newFileName,".");

			if(ArrayLen(safePostFix) neq 2) {
				response.success = 0;
				return serializeJSON({
					"uploaded": 0,
					"error": {
						"message": "File must have an extension type."
					}
				});
			}

			var safeName = rereplaceNoCase(safePostFix[1],"[[:space:]]","_","ALL");
			safeName = rereplaceNoCase(safeName,"[^[:alnum:]\_\-]","","ALL") & "." & safePostFix[2];
			var newFilePath=conditionalExpandPath(filePath) & m.globalConfig().getFileDelim() & safeName;

			fw.writeFromLocal(item.serverdirectory & m.globalConfig().getFileDelim() & item.serverfile, newFilePath);

			var info = {};
			info['filePath'] = newFilePath;
			m.event('fileBrowser',info).announceEvent('onAfterFileUpload');
		}
		else {
			fileDelete(item.serverdirectory & m.globalConfig().getFileDelim() & item.serverfile);
			response.success = 0;
			return serializeJSON({
				"uploaded": 0,
				"error": {
					"message": "File type not allowed."
				}
			});
		}

		var fileurl=getBaseResourcePath(arguments.siteid,arguments.resourcePath) & replace(arguments.directory,"\","/","all") & "/" & safeName;
		response.success = 1;

		if(response.success) {
			// this is the only one that counts
			return serializeJSON({
				"uploaded": 1,
				"fileName": safeName,
				"url": fileurl
			});
		}
		else {
			return serializeJSON({
				"uploaded": 0,
				"error": {
					"message": "Upload failed."
				}
			});
		}
	}

	remote any function upload( siteid,directory,formData,resourcePath,method,entityname,completepath,fieldnames,uploadfiles,csrf_token,csrf_token_expires)  {
		arguments.siteid == "" ? "default" : arguments.siteid;
		var m=getBean('m').init(arguments.siteid);
		var info = {};

		if(!m.validateCSRFTokens(context='upload')){
			throw(type="invalidTokens");
		}

		arguments.siteid == "" ? "default" : arguments.siteid;
		arguments.directory = arguments.directory == "" ? "" : arguments.directory;
		arguments.directory = rereplace(arguments.directory,"\\",application.configBean.getFileDelim(),"all");

		// hasrestrictedfiles
		var permission = checkPerms(arguments.siteid,'upload',arguments.resourcePath);
		var response = { success: 0,failed: [],saved: []};


		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var allowedExtensions = m.getBean('configBean').getFMAllowedExtensions();
		var tempDir = m.globalConfig().getTempDir();

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			throw(message="File path illegal");
		}

		//response.uploaded = fileUploadAll(destination=tempDir,nameconflict="makeunique");
		response.uploaded = fileUploadAll(tempdir,'',"makeunique");

		//do not return temp directory
		if(isStruct(response.uploaded) and structKeyExists(response.uploaded,"serverdirectory")) {
			structDelete(response.uploaded,"serverdirectory");
		}

		response.allowedExtensions = allowedExtensions;

		var fw = getBean('fileWriter');

		for(var i = 1; i lte ArrayLen(response.uploaded);i++ ) {
			var item = response.uploaded[i];
			var valid = false;
			if(listFindNoCase(allowedExtensions,item.serverfileext)) {
					try {
						// fix for . in filename
						var namePostFix = replace(item.clientfile,"~","","all");
						namePostFix = rereplace(namePostFix,"\.(.[^\.]*)$","~\1");
						var safePostFix = listToArray(namePostFix,"~");

						if(ArrayLen(safePostFix) neq 2) {
							response.success = 0;
							response.message = "File must have an extension";
							return response;
						}

						var safeName = rereplaceNoCase(safePostFix[1],"[[:space:]]","_","ALL");
						safeName = rereplaceNoCase(safeName,"[^[:alnum:]\_\-]","","ALL") & "." & safePostFix[2];
						var newFilePath=conditionalExpandPath(filePath) & m.globalConfig().getFileDelim() & safeName;

						var finalFilePath = conditionalExpandPath(filePath) & m.globalConfig().getFileDelim() & safeName;
						fw.writeFromLocal(item.serverdirectory & m.globalConfig().getFileDelim() & item.serverfile, finalFilePath);
						ArrayAppend(response.saved,item);
						info['filePath'] = finalFilePath;
						m.event('fileBrowser',info).announceEvent('onAfterFileUpload');
					}
					catch( any e ) {
						ArrayAppend(e.message,item);
					}
			}
			else {
				fileDelete(item.serverdirectory & m.globalConfig().getFileDelim() & item.serverfile);
				item.message = "File type not allowed";
				ArrayAppend(response.failed,item);
			}
		}

		response.success = 1;
		return response;
	}

	remote any function children( directory,resourcepath,method,entityname,completepath,fieldnames,siteid,csrf_token,csrf_token_expires) {
		var m=getBean('$').init(arguments.siteid);

		if(!m.validateCSRFTokens(context='children')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'children',resourcePath);
		var response = { success: 0,folders: [] };

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");

		if(!DirectoryExists(filePath)) {
			return response;
		}

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			throw(message="File path illegal");
		}

		var folders = directoryList(filePath,false,'name','','asc',"dir");

		if(ArrayLen(folders)) {
			response.folders = folders;
		}

		response.success = 1;
		return response;
	}

	remote any function move( siteid,directory,destination,filename,resourcePath,method,entityname,completepath,fieldnames,csrf_token,csrf_token_expires)  {
		var m=getBean('$').init(arguments.siteid);
		arguments.directory = rereplace(arguments.directory,"\\",application.configBean.getFileDelim(),"all");

		if(!m.validateCSRFTokens(context='move')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'move',resourcePath);
		var response = { success: 0,folders: [] };

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");
		var destinationPath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.destination,"\.{1,}","\.","all");
		var tempDir = m.globalConfig().getTempDir();

		if(!isPathLegal(arguments.resourcepath, conditionalExpandPath(filePath),arguments.siteid)){
			throw(message="Illegal file path A",errorcode ="invalidParameters");
		}
		if(!isPathLegal(arguments.resourcepath, conditionalExpandPath(destinationPath),arguments.siteid)){
			throw(message="Illegal file path B",errorcode ="invalidParameters");
		}

		if(!DirectoryExists(filePath) || !DirectoryExists(destinationPath)) {
			response.message = "File or destination does not exist";
			return response;
		}

		// always move to the temp directory first!!!
		var origin=conditionalExpandPath(filePath) & m.globalConfig().getFileDelim() & arguments.filename;
		var finalDestination=conditionalExpandPath(destinationPath) & m.globalConfig().getFileDelim() & arguments.filename;

		if(!isLegalFileName(arguments.filename)
			|| !isPathLegal(arguments.resourcepath,origin,arguments.siteid)
			|| !isPathLegal(arguments.resourcepath,finalDestination,arguments.siteid)) {
			throw(message="Illegal file path C",errorcode ="invalidParameters");
		}

		var fw = getBean('fileWriter');
		fw.moveFile(origin, tempDir & arguments.filename);
		fw.moveFile(tempDir & arguments.filename, finalDestination);

		var info = {};
		info['filePath'] = finalDestination;
		m.event('fileBrowser',info).announceEvent('onAfterFileMove');
		return response;
	}

	remote any function edit( siteid,directory,filename,filter="",pageIndex=1,resourcePath,method,entityname,completepath,fieldnames,csrf_token,csrf_token_expires) {
		arguments.siteid == "" ? "default" : arguments.siteid;
		arguments.pageindex == isNumeric(arguments.pageindex) ? arguments.pageindex : 1;

		var m = application.serviceFactory.getBean('m').init(arguments.siteid);
		var permission = checkPerms(arguments.siteid,'edit',arguments.resourcePath);
		var response = { success: 0};

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");
		var path = conditionalExpandPath(filePath) & application.configBean.getFileDelim() & arguments.filename;

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)
			|| !isLegalFileName(arguments.filename)
			|| !isPathLegal(arguments.resourcepath,path,arguments.siteid)) {
			throw(message="File path illegal");
		}

		try {
			var fw = getBean('fileWriter');
			var fileContent = fw.readFile(path);
		}
		catch( any e ) {
			response['error'] = e;
			return( e );
		}

		response['content'] = fileContent;

		var info = {};
		info['filePath'] = path;
		m.event('fileBrowser',info).announceEvent('onAfterFileEdit');

		response.success = 1;
		return response;

	}

	remote any function update( siteid,directory,filename,filter="",resourcePath,method,entityname,completepath,fieldnames,content,csrf_token,csrf_token_expires)  {
		arguments.siteid == "" ? "default" : arguments.siteid;

		var m = application.serviceFactory.getBean('m').init(arguments.siteid);

		if(!m.validateCSRFTokens(context='update')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'write',arguments.resourcePath);
		var response = { success: 0};

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");
		var path = conditionalExpandPath(filePath) & application.configBean.getFileDelim() & arguments.filename;

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)
			|| !isLegalFileName(arguments.filename)
			|| !isPathLegal(arguments.resourcepath,path,arguments.siteid)) {
			throw(message="File path illegal");
		}

		try {
			var fw = getBean('fileWriter');
			fw.writeFile(file=path, output=arguments.content, addNewLine=false);
		}
		catch( any e ) {
			response['error'] = e;
			return( e );
		}

		var info = {};
		info['filePath'] = path;
		m.event('fileBrowser',info).announceEvent('onAfterFileUpdate');


		response.success = 1;
		return response;
	}

	remote any function delete( siteid,directory,filename,filter="",pageIndex=1,resourcePath,method,entityname,completepath,fieldnames,csrf_token,csrf_token_expires) {
		arguments.siteid == "" ? "default" : arguments.siteid;
		var m=getBean('m').init(arguments.siteid);
		var info = {};

		if(!m.validateCSRFTokens(context='delete')){
			throw(type="invalidTokens");
		}

		arguments.pageindex == isNumeric(arguments.pageindex) ? arguments.pageindex : 1;

		var permission = checkPerms(arguments.siteid,'delete',arguments.resourcePath);
		var response = { success: 0};

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");
		var path = conditionalExpandPath(filePath) & application.configBean.getFileDelim() & arguments.filename;

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)
			|| !isLegalFileName(arguments.filename)
			|| !isPathLegal(arguments.resourcepath,path,arguments.siteid)) {
			throw(message="File path illegal");
		}

		var info = {};

		try {
			var fw = getBean('fileWriter');
			if(fw.checkDirectoryExists(path)) {
				var list = fw.getDirectoryList(directory=path, type="all");

				if(list.recordcount) {
					response.message = "Directory is not empty.";
					throw(message=response.message);
					return response;
				}
				else {
					info = getItemInfo(path);
					fw.deleteDir(directory=path, recurse=false);
					m.event('fileBrowser',info).announceEvent('onAfterFileDelete');

				}
			}
			else if(fw.checkFileExists(path)) {
				info = getItemInfo(path);
				fw.deleteFile(path);
				m.event('fileBrowser',info).announceEvent('onAfterFileDelete');
			}

		}
		catch( customExp e ) {
			response.success = 0;
			response.message = e.message;
			return response;
		}
		catch( any e ) {
			rethrow;
			return response;
		}

		response.success = 1;
		return response;
	}

	remote any function rename( siteid,directory,filename,name,filter="",pageIndex=1,resourcePath,method,entityname,completepath,fieldnames,csrf_token,csrf_token_expires)  {
		arguments.siteid == "" ? "default" : arguments.siteid;
		arguments.pageindex == isNumeric(arguments.pageindex) ? arguments.pageindex : 1;

		var m = application.serviceFactory.getBean('m').init(arguments.siteid);

		if(!m.validateCSRFTokens(context='rename')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'rename',arguments.resourcePath);
		var response = { success: 0};

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");
		var ext = rereplacenocase(arguments.filename,".[^\.]*","");
		var currentFilePath = conditionalexpandpath(filePath) & application.configBean.getFileDelim() & arguments.filename;

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)
			|| !isLegalFileName(arguments.filename)
			|| !isPathLegal(arguments.resourcepath,currentFilePath,arguments.siteid)) {
			throw(message="File path illegal");
		}

		var safeName = rereplaceNoCase(arguments.name,"[[:space:]]","_","ALL");
		safeName = rereplaceNoCase(safeName,"[^[:alnum:]\_\-]","","ALL");

		var dirPath = conditionalexpandpath(filePath);
		var delim = application.configBean.getFileDelim();
		var success = 0;
		var fw = getBean('fileWriter');
		var isFile = fw.checkFileExists(currentFilePath);

		if(isFile || fw.checkDirectoryExists(currentFilePath)) {
			var newName = isFile ? safeName & ext : safeName;
			var newFilePath = dirPath & delim & newName;

			if(!compare(newFilePath, currentFilePath)) {
				response.success = 1;
				return response;
			}

			// A rename that only changes the case names the same entry on a case-insensitive
			// filesystem, so only an entry spelled exactly like the new name is a collision.
			var caseOnly = !compareNoCase(newFilePath, currentFilePath);
			var nameTaken = false;
			if(caseOnly) {
				var rsDir = fw.getDirectoryList(directory=dirPath);
				for(var row in rsDir) {
					if(!compare(row.name, newName)) {
						nameTaken = true;
						break;
					}
				}
			}
			else {
				nameTaken = fw.checkFileExists(newFilePath) || fw.checkDirectoryExists(newFilePath);
			}

			// The move would silently overwrite an existing file.
			if(nameTaken) {
				response.message = "A file or folder with that name already exists.";
				return response;
			}

			try {
				// A case-only change goes through a temporary name: on a case-insensitive
				// filesystem a direct move would copy the file onto itself and then delete it.
				var tempPath = dirPath & delim & "." & newName & "-" & createUUID();
				var steps = caseOnly
					? [[currentFilePath, tempPath], [tempPath, newFilePath]]
					: [[currentFilePath, newFilePath]];
				for(var step in steps) {
					if(isFile) {
						fw.moveFile(step[1], step[2]);
					}
					else {
						fw.renameDir(directory=step[1], newDirectory=step[2]);
					}
				}
				success = 1;
			}
			catch( any e ) {
				return( e );
			}
		}

		if(success) {
			var info = {};
			info['filePath'] = newFilePath;
			m.event('fileBrowser',info).announceEvent('onAfterFileRename');
		}

		response.success = success;
		return response;
	}

	remote any function addFolder( siteid,directory,name,filter="",pageIndex=1,resourcePath,method,entityname,completepath,fieldnames,csrf_token,csrf_token_expires)  {
		arguments.siteid == "" ? "default" : arguments.siteid;
		arguments.pageindex == isNumeric(arguments.pageindex) ? arguments.pageindex : 1;

		var m = application.serviceFactory.getBean('m').init(arguments.siteid);

		if(!m.validateCSRFTokens(context='addfolder')){
			throw(type="invalidTokens");
		}

		var permission = checkPerms(arguments.siteid,'addFolder',arguments.resourcePath);
		var response = { success: 0};

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			throw(message="File path illegal");
		}

		var cleanName = rereplaceNoCase(arguments.name,"[[:space:]]","_","ALL");
		cleanName = rereplaceNoCase(cleanName,"[^[:alnum:]\_\-]","","ALL");

		if(!len(cleanName)) {
			throw(message="File name must contain at least one letter/number");
		}

		try {
			var fw = getBean('fileWriter');
			fw.createDir(directory=conditionalExpandPath(filePath) & application.configBean.getFileDelim() & cleanName);
		}
		catch( any e ) {
			return( e );
		}

		var info = {};
		info['filePath'] = conditionalExpandPath(filePath) & application.configBean.getFileDelim() & arguments.name;
		m.event('fileBrowser',info).announceEvent('onAfterCreateFolder');


		return true;
	}

	private any function getResourceBundle(siteid) {
		arguments.siteid == "" ? "default" : arguments.siteid;
		var m=getBean('$').init(arguments.siteid);
		var rb = application.rbFactory.getKeyStructure(session.rb,'filebrowser');

		return rb;
	}

	remote any function browse( siteid,directory,filterResults="",pageIndex=1,sortOn,sortDir,resourcePath,itemsPerPage=20,settings=0,method,entityname)  {

		arguments.siteid == "" ? "default" : arguments.siteid;
		arguments.pageindex == isNumeric(arguments.pageindex) ? arguments.pageindex : 1;

		var m=getBean('$').init(arguments.siteid);
		var permission = checkPerms(arguments.siteid,'browse',arguments.resourcePath);
		var response = { success: 0,dne: 0};
		var editfilelist = "txt,html,htm,css,less,scss";
		var imagelist = "gif,jpg,jpeg,png";

		if(!permission.success) {
			response.permission = permission;
			response.message = permission.message;
			return response;
		}

		if(arguments.settings) {
			// list of allowable editable files and files displayed as "images"
			editfilelist = m.globalConfig().getValue(property='filebrowsereditlist',defaultValue=editfilelist); // settings.ini.cfm: filebrowsereditlist
			imagelist = m.globalConfig().get(property='filebrowserimagelist',defaultValue=imagelist); // settings.ini.cfm: filebrowserimagelist
			var rb = getResourceBundle(arguments.siteid);
			response.settings = {
				editfilelist: editfilelist,
				imagelist: imagelist,
				rb: rb
			};
		}

		var baseFilePath = getBaseFileDir( arguments.siteid,arguments.resourcePath );
		var expandedBaseFilePath = conditionalExpandPath(baseFilePath);
		var filePath = baseFilePath  & m.globalConfig().getFileDelim() & rereplace(arguments.directory,"\.{1,}","\.","all");
		var expandedFilePath = conditionalExpandPath(filePath);
		var fw = getBean('fileWriter');

		// directory does not exist
		if(!fw.checkDirectoryExists(conditionalExpandPath(filePath))) {
			response['dne'] = 1;
			structDelete(cookie,'fbFolderTree');
			filePath = baseFilePath;
			return response;
		}

		if(!isPathLegal(arguments.resourcepath,conditionalExpandPath(filePath),arguments.siteid)) {
			throw(message="File path illegal");
		}

		var frow = {};

		response['items'] = [];
		response['links'] = {};
		response['folders'] = [];
		response['itemsperpage'] = arguments.itemsPerPage;

		response['directory'] = arguments.directory == "" ? "" : arguments.directory;
		response['directory'] = rereplace(response['directory'],"\\","\/","all");
		response['directory'] = rereplace(response['directory'],"$\\","");

		// Always resolve through getBaseResourcePath() so FilePoolID (shared File
		// Pools) is honored consistently for every resourcePath - see PR #427.
		var complete = (m.siteConfig('isremote') || (isdefined('arguments.completepath') && isBoolean(arguments.completepath) && arguments.completepath));
		var preAssetPath = getBaseResourcePath(siteid=arguments.siteid,resourcePath=arguments.resourcePath,complete=complete);
		preAssetPath = preAssetPath & response['directory'];

		var rsDirectory = fw.getDirectoryList(directory=conditionalExpandPath(filePath), type="all");

		response['startindex'] = 1 + response['itemsperpage'] * pageIndex - response['itemsperpage'];
		response['endindex'] = response['startindex'] + response['itemsperpage'] - 1;

		if (application.configBean.getValue('fmcaseinsensitive') == 'true') {
			var sqlString = "SELECT *, UPPER(name) AS upper_name from rsDirectory";
		} else {
			var sqlString = "SELECT * from rsDirectory";
		}

		var qryParams = [];
		if(len(arguments.filterResults)) {
			sqlString &= " where UPPER(name) LIKE :filtername";
			qryParams = [ filtername= { value="%#UCase(arguments.filterResults)#%", sqltype='varchar' } ];
		}

		if (application.configBean.getValue('fmcaseinsensitive') == 'true') {
			sqlString &= " ORDER by type,upper_name";
		} else {
			sqlString &= " ORDER by type,name";
		}

		var rsFiles = "";
		var rsPrefix = "";

		rsFiles = QueryExecute( sql= sqlString, params = qryParams, options= { dbtype = "query", result = "rsPrefix"} );

		queryAddColumn(rsFiles,'subfolder',[]);
		for(var i = 1;i <= rsFiles.recordcount;i++) {
			rsFiles['subfolder'][i] = response['directory'];
		}

		var rootpath= m.getBean('utility').getRequestProtocol() & "://" & m.getBean('utility').getRequestHost() & m.globalConfig('context');

		response['endindex'] = response['endindex'] > rsFiles.recordCount ? rsFiles.recordCount : response['endindex'];

		response['totalpages'] = ceiling(rsFiles.recordCount / response['itemsperpage']);
		response['totalitems'] = 1;
		response['rootpath'] = rootpath;
		response['pageindex'] = arguments.pageindex;
		response['totalitems'] = rsFiles.recordCount;
		response['pre'] = serializeJSON(rsPrefix);

		var rowType = "";
		for(var x = response['startindex'];x <= response['endindex'];x++) {


			frow = {};
			// cfdirectory / engine queries may use "file"/"dir" (Lucee) or "File"/"Dir" (ACF); normalize for UI isfile / folder icons
			rowType = trim(toString(rsFiles['type'][x]));
			frow['isfile'] = (compareNoCase(rowType, 'file') eq 0) ? 1 : 0;
			frow['isfolder'] = (compareNoCase(rowType, 'dir') eq 0 || compareNoCase(rowType, 'directory') eq 0) ? 1 : 0;
			frow['fullname'] = rsFiles['name'][x];
			frow['size'] = int(rsFiles['size'][x]/1000);
			frow['name'] = rereplace(frow['fullname'],"\..*","");
			frow['type'] = rsFiles['type'][x];
			frow['ext'] = rereplace(frow['fullname'],".[^\.]*\.","");
			frow['isimage'] = listfind(imagelist,frow['ext']);

			frow['info'] = {};
			if(frow['isfile']) {
				frow['ext'] = rereplace(frow['fullname'],".[^\.]*\.","");
			if( frow['isimage'] ) {
			// Reading an image could fail
			var localImagePath = "";
			try {
					localImagePath = fw.resolveToLocal(conditionalExpandPath(filePath) & application.configBean.getFileDelim() & frow['fullname']);
					var readImage = imageRead(localImagePath);
					var iinfo = imageInfo(readImage);
					if( isStruct(iinfo)) {
							frow['info']['height'] = iinfo.height;
							frow['info']['width'] = iinfo.width;
						}
				} catch (any e) {
					// Do nothing; reading image has failed, no width and height info is available
				} finally {
					if(len(localImagePath)) {
						fw.releaseLocal(localImagePath);
					}
				}
			}
			}

			frow['lastmodified'] = rsFiles['datelastmodified'][x];
			frow['lastmodifiedshort'] = LSDateFormat(rsFiles['datelastmodified'][x],m.getShortDateFormat());
			frow['subfolder'] = rsFiles['subfolder'][x];
			frow['url'] = preAssetPath & "/" & frow['fullname'];

			ArrayAppend(response['items'],frow,true);
		}

		var apiEndpoint=m.siteConfig().getApi(type="json", version="v1").getEndpoint();

		var baseurl=apiEndpoint & "/filebrowser/browse?directory=#esapiEncode("url",arguments.directory)#&resourcepath=#esapiEncode("url",arguments.resourcepath)#&pageIndex=";
		if(response.totalpages > 1) {
			if(response.pageindex < response.totalpages) {
				response['links']['next'] = baseurl & response.pageindex+1;
				response['links']['last'] = baseurl & response.totalpages;
			}
			if(response.pageindex > 1) {
				response['links']['first'] =baseurl & 1;
				response['links']['previous'] = baseurl & (response.pageindex-1);
			}
		}

		response.success = 1;
		return response;

	}

	// mod from fileWriter.cfc
	function conditionalExpandPath(path){
		// windows
		if(structKeyExists(server,"separator") and structKeyExists(server.separator,"file") and server.separator.file == "\" ) {
			return expandPath(arguments.path);
		// else aka linux/mac/...
		} else {
			if(directoryExists(path)){
				return path;
			} else{
				var expandedPath=expandPath(arguments.path);
				if(directoryExists(expandedPath)){
					return expandedPath;
				} else {
					return arguments.path;
				}
			}
		}
	}

	function isPathLegal(resourcePath,path,siteid){
		if(!hasPermission(arguments.resourcePath)) {
			return false;
		}

		var rootPath = canonicalizeForContainment(conditionalExpandPath(getBaseFileDir(arguments.siteid,arguments.resourcePath)));
		var targetPath = canonicalizeForContainment(arguments.path);

		// Fail closed if either path could not be resolved.
		if(!len(rootPath) || !len(targetPath)) {
			return false;
		}

		return isContainedWithin(targetPath,rootPath);
	}

	/**
	 * True only when filename is a single path segment. Callers build the target
	 * as <validated directory> & delim & filename, so a filename that adds or
	 * climbs a segment would escape the directory isPathLegal() approved.
	 * Rejects separators and names made only of dots/whitespace ('.', '..', and
	 * '.. ', which Windows normalizes to '..').
	 */
	function isLegalFileName(filename=""){
		return isSimpleValue(arguments.filename)
			&& len(arguments.filename)
			&& !reFind("^[.[:space:]]+$",arguments.filename)
			&& !reFind("[/\\]",arguments.filename);
	}

	/**
	 * Resolve a path to a canonical absolute path for a security containment
	 * check: resolve '..'/'.' segments and symlinks and normalize separators to
	 * '/'. Callers resolve mappings with conditionalExpandPath() first, so the
	 * resulting path is canonicalized directly - expandPath is deliberately avoided
	 * because, for a non-existent absolute path, it re-prepends the web root and
	 * produces a doubled path. Returns an empty string when the path cannot be
	 * resolved so callers fail closed.
	 */
	private function canonicalizeForContainment(path){
		try {
			var canonical = createObject("java","java.io.File").init(arguments.path).getCanonicalPath();
			return replace(canonical,"\","/","ALL");
		} catch(any e) {
			return "";
		}
	}

	/**
	 * True only when target is the root itself or a descendant of it, compared
	 * on a path-separator boundary so a sibling whose name merely starts with
	 * the root name (e.g. '/assets-evil' vs '/assets') is not treated as
	 * contained.
	 */
	private function isContainedWithin(target,root){
		var normalizedRoot = arguments.root;
		if(right(normalizedRoot,1) == "/") {
			normalizedRoot = left(normalizedRoot,len(normalizedRoot)-1);
		}

		if(lcase(arguments.target) == lcase(normalizedRoot)) {
			return true;
		}

		var rootWithDelim = normalizedRoot & "/";
		return len(arguments.target) > len(rootWithDelim)
			&& lcase(left(arguments.target,len(rootWithDelim))) == lcase(rootWithDelim);
	}

	function hasPermission(resourcePath) {
		var sessionData=getSession();
		if(arguments.resourcePath != 'User_Assets' && (!isdefined('sessionData.mura.memberships') || !listFind(sessionData.mura.memberships,'S2'))){
			return false;
		}

		return true;
	}

}
