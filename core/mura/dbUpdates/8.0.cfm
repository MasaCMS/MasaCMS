<cfscript>
  dbUtility.dropTable(table="trazunasettings");

  // toauthtokens.token held a 35 character value; the hash of the default algorithm needs a wider key column.
  getBean("oauthToken").checkSchema();
  dbUtility.purgeCache();

  // Remember-me tokens: beanORM creates the table and columns. The indexes use raw SQL because
  // dbUtility.addIndex() can't create unique or composite indexes, or choose the index name.
  getBean("rememberMeToken").checkSchema();
  dbUtility.purgeCache();

  rememberMeIndexNames="";
  for ( rememberMeIndex in dbUtility.indexes("tremembertokens") ) {
    rememberMeIndexNames=listAppend(rememberMeIndexNames,rememberMeIndex.name);
  }

  if ( !listFindNoCase(rememberMeIndexNames,"UQ_tremembertokens_selector") ) {
    queryExecute("CREATE UNIQUE INDEX UQ_tremembertokens_selector ON tremembertokens (selector)");
  }
  if ( !listFindNoCase(rememberMeIndexNames,"IX_tremembertokens_user_site") ) {
    queryExecute("CREATE INDEX IX_tremembertokens_user_site ON tremembertokens (userID, siteID)");
  }
  if ( !listFindNoCase(rememberMeIndexNames,"IX_tremembertokens_expiry") ) {
    queryExecute("CREATE INDEX IX_tremembertokens_expiry ON tremembertokens (expires, lastused)");
  }

  dbUtility.purgeCache();

  // the primary key of tcontentpublicsubmissionapprovals.
  // MSSQL and PostgreSQL installs created siteid as nullable without a primary key. MSSQL refuses a
  // primary key on a nullable column, and both fail on NULL or duplicate rows, so clean the data and
  // make siteid NOT NULL first (only while the primary key is still missing).
  try {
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
  } catch(Any e) {
    // Not serializeJSON(e): on ACF it fails for database exceptions ("Java object tree too complex"),
    // which hides the real error and aborts the reload.
    writeLog(text="tcontentpublicsubmissionapprovals primary key: #e.message# #e.detail#", type="error");
  }
</cfscript>
