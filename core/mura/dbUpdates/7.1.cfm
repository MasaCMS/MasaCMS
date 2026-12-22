<cfscript>
    getBean('entity').checkSchema();
    dbUtility.setTable("tsettings")
    .addColumn(column="scaffolding",dataType="int");

    dbUtility.setTable("tclustercommands").addIndex("created");

		dbUtility.setTable('tcontentrelated').addIndex("relatedContentSetID");

		try{
			dbUtility.setTable('tcontentfeeditems').addPrimaryKey('feedID,itemID');
		} catch(Any e){
			writeLog(serializeJSON(e));
		}

		try{
				dbUtility.setTable('tformresponsequestions').addPrimaryKey('responseID,formID,formfield');
		} catch(Any e){
			writeLog(serializeJSON(e));
		}
		try{
			dbUtility.setTable('tpermissions').addPrimaryKey('ContentID,GroupID,SiteID,Type');
		} catch(Any e){
			writeLog(serializeJSON(e));
		}

</cfscript>

<cfquery name="rsCheck">
	select siteID from tsettings where siteid not in(
		select siteid from tcontent where type='Module' and moduleID='00000000000000000000000000000000016'
	)
</cfquery>

<cfif rsCheck.recordcount>
	<cfloop query="rsCheck">
		<cfquery>
		INSERT INTO tcontent
		(
			SiteID
			,ModuleID
			,ParentID
			,ContentID
			,ContentHistID
			,Type
			,subType
			,Active
			,Title
      ,Display
			,Approved
			,IsNav
			,forceSSL
		) VALUES  (
			<cfqueryparam cfsqltype="cf_sql_varchar" value="#rsCheck.siteid#">
			,'00000000000000000000000000000000016'
			,'00000000000000000000000000000000END'
			,'00000000000000000000000000000000016'
			,'#createUUID()#'
			,'Module'
			,'default'
			,1
			,'Masa CMS ORM Scaffolding'
			,1
			,1
			,1
			,0
		)
		</cfquery>
	</cfloop>
</cfif>

<cfscript>
try{
	dbUtility.setTable('tcontent')
		.addPrimaryKey('TContent_ID')
		.addIndex('ContentID')
		.addIndex('ContentHistID')
		.addIndex('SiteID')
		.addIndex('ParentID')
		.addIndex('RemoteID')
		.addIndex('ModuleID')
		.addIndex('changesetID')
		.addIndex('mobileExclude');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentstats')
		.addPrimaryKey('contentID,siteID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentassignments')
		.addPrimaryKey('contentID,contentHistID,siteID,userID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentcategories')
		.addPrimaryKey('categoryID')
		.addIndex('siteID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentcategoryassign')
		.addPrimaryKey('contentHistID,categoryID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentcomments')
		.addPrimaryKey('commentid')
		.addIndex('contentid');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentfeedadvancedparams')
		.addPrimaryKey('paramID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentfeeds')
		.addPrimaryKey('feedID')
		.addIndex('siteID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentobjects')
		.addPrimaryKey('ContentHistID,ObjectID,Object,ColumnID')
		.addIndex('SiteID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentratings')
		.addPrimaryKey('contentID,userID,siteID')
		.addIndex('entered');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tcontentrelated')
		.addPrimaryKey('contentHistID,relatedID,contentID,siteID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('temails')
		.addPrimaryKey('EmailID')
		.addIndex('siteid');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tfiles')
		.addPrimaryKey('fileID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tformresponsepackets')
		.addPrimaryKey('ResponseID')
		.addIndex('FormID,SiteID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tredirects')
		.addPrimaryKey('redirectID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tuseraddresses')
		.addPrimaryKey('addressID')
		.addIndex('longitude')
		.addIndex('latitude')
		.addIndex('userID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tusers')
		.addPrimaryKey('userID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tusersfavorites')
		.addPrimaryKey('favoriteID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tusersinterests')
		.addPrimaryKey('userID,categoryID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tusersmemb')
		.addPrimaryKey('UserID,GroupID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	// MSSQL and PostgreSQL installs created siteid as nullable without a primary key.
	// MSSQL refuses a primary key on a nullable column, and both fail on NULL or duplicate rows,
	// so clean the data and make siteid NOT NULL first (only while the primary key is still missing).
	if ( listFindNoCase("mssql,postgresql",getDbType())
		&& !dbUtility.primaryKeyExists('tcontentpublicsubmissionapprovals') ) {

		queryExecute("
			UPDATE tcontentpublicsubmissionapprovals
			SET siteid = (SELECT MIN(c.siteid) FROM tcontent c WHERE c.contentid = tcontentpublicsubmissionapprovals.contentid)
			WHERE siteid IS NULL
		");
		queryExecute("DELETE FROM tcontentpublicsubmissionapprovals WHERE siteid IS NULL");

		if ( getDbType() == "mssql" ) {
			// Keep one row per (contentid, siteid), preferring an approved one
			queryExecute("
				WITH dupes AS (
					SELECT ROW_NUMBER() OVER (PARTITION BY contentid, siteid ORDER BY isApproved DESC) AS rn
					FROM tcontentpublicsubmissionapprovals
				)
				DELETE FROM dupes WHERE rn > 1
			");
			// SQL Server refuses to change the nullability of a column that an index depends on
			// (error 5074), and the install script put an index on siteid. Drop the indexes on
			// siteid by their real names, change the column and add the index again, also if the
			// change fails. Same type and length as the install script.
			rsSubmissionApprovalIndexes = queryExecute("
				SELECT DISTINCT i.name
				FROM sys.indexes i
				INNER JOIN sys.index_columns ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id
				INNER JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
				WHERE i.object_id = OBJECT_ID('tcontentpublicsubmissionapprovals')
				AND c.name = 'siteid'
				AND i.is_primary_key = 0
			");
			for ( submissionApprovalIndex in rsSubmissionApprovalIndexes ) {
				queryExecute("DROP INDEX [#submissionApprovalIndex.name#] ON tcontentpublicsubmissionapprovals");
			}
			dbUtility.purgeCache();
			try {
				queryExecute("ALTER TABLE tcontentpublicsubmissionapprovals ALTER COLUMN siteid varchar(25) NOT NULL");
			} finally {
				dbUtility.purgeCache();
				dbUtility.setTable('tcontentpublicsubmissionapprovals').addIndex('siteID');
			}
		} else {
			queryExecute("
				DELETE FROM tcontentpublicsubmissionapprovals
				WHERE ctid NOT IN (
					SELECT DISTINCT ON (contentid, siteid) ctid
					FROM tcontentpublicsubmissionapprovals
					ORDER BY contentid, siteid, isApproved DESC NULLS LAST
				)
			");
			queryExecute("ALTER TABLE tcontentpublicsubmissionapprovals ALTER COLUMN siteid SET NOT NULL");
		}
		dbUtility.purgeCache();
	}

	dbUtility.setTable('tcontentpublicsubmissionapprovals')
		.addPrimaryKey('contentID,siteID');
} catch(Any e){
	// Not serializeJSON(e): on ACF it fails for database exceptions ("Java object tree too complex"),
	// which hides the real error and aborts the reload.
	writeLog(text="MASA-491 tcontentpublicsubmissionapprovals primary key: #e.message# #e.detail#", type="error");
}

try{
	dbUtility.setTable('tcontenttags')
		.addPrimaryKey('tagID')
		.addIndex('contentHistID')
		.addIndex('siteID')
		.addIndex('contentID')
		.addIndex('tag');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tuserstags')
		.addPrimaryKey('tagID')
		.addIndex('userID')
		.addIndex('siteID')
		.addIndex('tag');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tclassextenddatauseractivity')
		.addPrimaryKey('dataID')
		.addIndex('baseID')
		.addIndex('attributeID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tclassextenddata')
		.addPrimaryKey('dataID')
		.addIndex('baseID')
		.addIndex('attributeID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tclassextend')
		.addPrimaryKey('subTypeID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tclassextendattributes')
		.addPrimaryKey('attributeID')
		.addIndex('extendSetID');
} catch(Any e){
	writeLog(serializeJSON(e));
}

try{
	dbUtility.setTable('tclassextendsets')
		.addPrimaryKey('extendSetID')
		.addIndex('subTypeID');
} catch(Any e){
	writeLog(serializeJSON(e));
}
</cfscript>
