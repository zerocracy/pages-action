<?xml version="1.0" encoding="UTF-8"?>
<!--
* SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
* SPDX-License-Identifier: MIT
-->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:z="https://www.zerocracy.com" version="2.0" exclude-result-prefixes="xs z">
  <xsl:function name="z:counted" as="xs:string">
    <xsl:param name="n"/>
    <xsl:param name="noun" as="xs:string"/>
    <xsl:sequence select="concat($n, ' ', $noun, if (string($n) = '1') then '' else 's')"/>
  </xsl:function>
  <xsl:template match="/" mode="repositories">
    <xsl:variable name="repositories" as="element(f)*">
      <xsl:for-each-group select="/fb/f[what='repo-details']" group-by="if (not(repository/v) and repository castable as xs:positiveInteger) then concat((where, 'github')[1], ':', xs:integer(repository)) else generate-id()">
        <xsl:for-each select="current-group()">
          <xsl:sort select="if (_time castable as xs:dateTime) then xs:dateTime(_time) else ()" order="descending"/>
          <xsl:sort select="if (z:value(updated_at) castable as xs:dateTime) then xs:dateTime(z:value(updated_at)) else ()" order="descending"/>
          <xsl:sort select="if (_id castable as xs:integer) then xs:integer(_id) else ()" order="descending"/>
          <xsl:if test="position() = 1">
            <xsl:sequence select="."/>
          </xsl:if>
        </xsl:for-each>
      </xsl:for-each-group>
    </xsl:variable>
    <xsl:if test="exists($repositories)">
      <div class="repositories">
        <h2>
          <xsl:text>Repositories where the work is happening</xsl:text>
        </h2>
        <ul>
          <xsl:for-each select="$repositories">
            <xsl:sort select="lower-case(normalize-space(z:value(repository_name)))"/>
            <xsl:variable name="repo" select="normalize-space(z:value(repository_name))"/>
            <xsl:variable name="updated" select="normalize-space(z:value(updated_at))[matches(., '^[0-9]{4}-[0-9]{2}-[0-9]{2}(T|$)')][. castable as xs:dateTime or . castable as xs:date]"/>
            <li>
              <xsl:choose>
                <xsl:when test="$repo != ''">
                  <a href="https://github.com/{$repo}">
                    <xsl:value-of select="$repo"/>
                  </a>
                </xsl:when>
                <xsl:when test="normalize-space(z:value(repository)) != ''">
                  <xsl:text>Repository #</xsl:text>
                  <xsl:value-of select="z:value(repository)"/>
                </xsl:when>
                <xsl:otherwise>
                  <xsl:text>Unknown repository</xsl:text>
                </xsl:otherwise>
              </xsl:choose>
              <xsl:if test="z:value(description) != ''">
                <xsl:text> </xsl:text>
                <xsl:value-of select="z:value(description)"/>
              </xsl:if>
              <xsl:variable name="figures" as="xs:string*">
                <xsl:if test="normalize-space(z:value(stars)) != ''">
                  <xsl:sequence select="z:counted(z:value(stars), 'star')"/>
                </xsl:if>
                <xsl:if test="normalize-space(z:value(forks)) != ''">
                  <xsl:sequence select="z:counted(z:value(forks), 'fork')"/>
                </xsl:if>
                <xsl:if test="normalize-space(z:value(language)) != ''">
                  <xsl:sequence select="z:value(language)"/>
                </xsl:if>
                <xsl:if test="normalize-space(z:value(open_issues)) != ''">
                  <xsl:variable name="noun" select="if (z:value(open_issues) = '1') then 'issue or pull request' else 'issues and pull requests'"/>
                  <xsl:sequence select="concat(z:value(open_issues), ' open ', $noun)"/>
                </xsl:if>
              </xsl:variable>
              <xsl:if test="exists($figures) or exists($updated)">
                <xsl:text> [ </xsl:text>
                <xsl:value-of select="string-join($figures, ' · ')"/>
                <xsl:if test="exists($updated)">
                  <xsl:if test="exists($figures)">
                    <xsl:text> · </xsl:text>
                  </xsl:if>
                  <xsl:text>updated </xsl:text>
                  <time class="relative-time" datetime="{$updated}" title="{substring($updated, 1, 10)}">
                    <xsl:value-of select="substring($updated, 1, 10)"/>
                  </time>
                </xsl:if>
                <xsl:text> ]</xsl:text>
              </xsl:if>
            </li>
          </xsl:for-each>
        </ul>
      </div>
    </xsl:if>
  </xsl:template>
</xsl:stylesheet>
