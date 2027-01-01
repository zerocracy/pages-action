<?xml version="1.0" encoding="UTF-8"?>
<!--
* SPDX-FileCopyrightText: Copyright (c) 2024-2026 Zerocracy
* SPDX-License-Identifier: MIT
-->
<xsl:stylesheet xmlns:xsl="http://www.w3.org/1999/XSL/Transform" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:z="https://www.zerocracy.com" version="2.0" exclude-result-prefixes="xs z">
  <xsl:variable name="dot_facts" select="/fb/f[what='dimensions-of-terrain' and z:when(when) &gt; $since and z:when(when) &lt;= xs:dateTime($today)]"/>
  <xsl:template match="/" mode="dot">
    <xsl:choose>
      <xsl:when test="empty(z:dimensions($dot_facts))">
        <p class="darkred">
          <xsl:text>There is no information about the dimensions of terrain.</xsl:text>
        </p>
      </xsl:when>
      <xsl:otherwise>
        <xsl:apply-templates select="/fb" mode="dot-non-empty"/>
      </xsl:otherwise>
    </xsl:choose>
  </xsl:template>
  <xsl:template match="/fb" mode="dot-non-empty">
    <h2>
      <xsl:text>Dimensions of Terrain (DoT)</xsl:text>
    </h2>
    <xsl:variable name="first" select="xs:dateTime(z:monday(1))"/>
    <xsl:variable name="weekly" as="element(week)*">
      <xsl:for-each-group select="$dot_facts" group-by="1 + floor((z:when(when) - $first) div xs:dayTimeDuration('P7D'))">
        <xsl:variable name="sorted" as="element(f)*">
          <xsl:perform-sort select="current-group()">
            <xsl:sort select="z:when(when)"/>
            <xsl:sort select="if (_id castable as xs:integer) then xs:integer(_id) else ()"/>
          </xsl:perform-sort>
        </xsl:variable>
        <week number="{current-grouping-key()}">
          <xsl:for-each-group select="for $f in $sorted return z:dimensions($f)" group-by="name()">
            <xsl:copy-of select="current-group()[last()]"/>
          </xsl:for-each-group>
        </week>
      </xsl:for-each-group>
    </xsl:variable>
    <table>
      <colgroup>
        <!-- Name -->
        <col/>
        <xsl:for-each select="1 to $weeks">
          <!-- Weeks -->
          <col style="width: 4em;"/>
        </xsl:for-each>
      </colgroup>
      <thead>
        <tr>
          <th>
            <xsl:text>Dimension</xsl:text>
          </th>
          <xsl:for-each select="1 to $weeks">
            <th class="right">
              <xsl:variable name="week" select="xs:integer(.)"/>
              <xsl:variable name="d" select="xs:dateTime($today) - xs:dayTimeDuration(concat('P', ($weeks - $week) * 7, 'D'))"/>
              <xsl:variable name="iso" select="z:iso-week($d)"/>
              <xsl:variable name="w" select="xs:integer(substring-after($iso, '-W'))"/>
              <xsl:attribute name="title">
                <xsl:text>Week #</xsl:text>
                <xsl:value-of select="$w"/>
                <xsl:text> in </xsl:text>
                <xsl:value-of select="substring-before($iso, '-W')"/>
                <xsl:text>, starting on Monday </xsl:text>
                <xsl:value-of select="z:day(z:monday($week))"/>
              </xsl:attribute>
              <xsl:text>w</xsl:text>
              <xsl:value-of select="$w"/>
            </th>
          </xsl:for-each>
        </tr>
      </thead>
      <tbody>
        <xsl:for-each select="distinct-values(z:dimensions($dot_facts)/name())">
          <xsl:sort select="." data-type="text"/>
          <xsl:variable name="n" select="."/>
          <tr>
            <td class="ff">
              <xsl:value-of select="$n"/>
            </td>
            <xsl:for-each select="1 to $weeks">
              <xsl:variable name="week" select="."/>
              <xsl:variable name="measurement" select="$weekly[@number=$week]/*[name()=$n]"/>
              <td class="ff right">
                <xsl:value-of select="if ($measurement) then z:value($measurement) else ' '"/>
              </td>
            </xsl:for-each>
          </tr>
        </xsl:for-each>
      </tbody>
    </table>
  </xsl:template>
  <xsl:function name="z:dimensions" as="element()*">
    <xsl:param name="facts" as="element(f)*"/>
    <xsl:sequence select="$facts/*[contains(name(), '_') and not(starts-with(name(), '_')) and normalize-space(z:value(.)) != '' and (not((@t, v[1]/@t) = 'F') or exists(z:num(.)))]"/>
  </xsl:function>
</xsl:stylesheet>
